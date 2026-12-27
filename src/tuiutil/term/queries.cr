module TUIUtil
  # The terminal's own colors, sent at start and whenever they change, when the program asks for them.
  #
  # Terminals that do not tell their colors send none.
  class ColorsMsg < Msg
    getter background : Color
    # The color of text without a style, nil when the terminal tells only the background.
    getter text : Color?

    def initialize(@background : Color, @text : Color? = nil)
    end

    # Returns whether the background is dark.
    def dark? : Bool
      @background.luma < (@text.try(&.luma) || 128.0)
    end
  end

  # What a terminal says about one of its modes.
  enum ModeState
    # The terminal does not know the mode, or does not answer.
    Unknown     = 0
    Set         = 1
    Reset       = 2
    AlwaysSet   = 3
    AlwaysReset = 4

    # Returns whether the mode is on or can be turned on.
    def supported? : Bool
      set? || reset? || always_set?
    end
  end

  # The answer to `TUIUtil.ask_mode`.
  class ModeMsg < Msg
    getter mode : Int32
    getter state : ModeState

    delegate supported?, to: @state

    def initialize(@mode : Int32, @state : ModeState)
    end
  end

  # Returns a command that asks the terminal about its private mode *mode*, such as 2026 for synchronized output. The
  # answer arrives as a `ModeMsg`, also when the terminal does not know the mode.
  def self.ask_mode(mode : Int32) : Cmd
    -> { Queries::Request.new(mode).as(Msg?) }
  end

  # Asks the terminal about itself and reads the answers.
  #
  # `Program` and `Session` each keep one; models use `TUIUtil.ask_mode`.
  class Queries
    # Asks the program to ask the terminal about a mode.
    class Request < Msg
      include HostRequest

      getter mode : Int32

      # :nodoc:
      def initialize(@mode : Int32)
      end
    end

    # An answer of the terminal: an OSC body without its introducer and terminator, or a CSI without its introducer.
    # :nodoc:
    class Reply < Msg
      getter body : String

      def initialize(@body : String)
      end
    end

    # Tells that the terminal had its time to answer question *number*.
    # :nodoc:
    class LateMsg < Msg
      getter number : Int32

      def initialize(@number : Int32)
      end
    end

    # A question without its last answer. *mode* is nil once the mode is known, and for the colors. *probe* hears the
    # state in place of the model, and *done* is called when the question ends, answered or not.
    private record Question, number : Int32, mode : Int32?, probe : Proc(ModeState, Nil)? = nil,
      done : Proc(Nil)? = nil

    # Reports of a changed color scheme.
    COLORS_ON  = "\e[?2031h"
    COLORS_OFF = "\e[?2031l"
    ASK_COLORS = "\e]10;?\e\\\e]11;?\e\\"
    # Asks for the device attributes. Every terminal answers that, and in order, so what is unanswered by then stays so.
    ASK_END = "\e[c"
    # How long the terminal has to answer.
    PATIENCE = 500.milliseconds

    # The number of the latest question.
    # :nodoc:
    getter number : Int32 = 0

    @questions = [] of Question
    # Whether the terminal is ours to ask for its colors.
    @active = false
    @text : Color? = nil
    # The colors last told.
    @told : {Color, Color?}? = nil

    # Writes questions to *output*. *colors* asks for the terminal's colors, at start and after changes.
    def initialize(@output : IO, *, @colors : Bool = false)
    end

    # Asks about private mode *mode*; the answer arrives as a `ModeMsg`.
    def ask_mode(mode : Int32) : Nil
      ask("\e[?#{mode}$p", mode)
    end

    # Asks about private mode *mode* and calls *block* with its state, of which the model hears nothing.
    # :nodoc:
    def probe(mode : Int32, &block : ModeState ->) : Nil
      ask("\e[?#{mode}$p", mode, block)
    end

    # Writes the question *sequence*, whose answer someone else reads, and calls *block* once it came or will not come.
    # :nodoc:
    def ask(sequence : String, &block : ->) : Nil
      ask(sequence, nil, nil, block)
    end

    # Returns whether answers are outstanding.
    def pending? : Bool
      !@questions.empty?
    end

    # Starts to follow the terminal's colors, if they are wanted.
    # :nodoc:
    def announce : Nil
      return unless @colors
      @active = true
      @output << COLORS_ON
      ask_colors
    end

    # Stops following the terminal's colors. Answers may still be outstanding.
    # :nodoc:
    def withdraw : Nil
      return unless @active
      @active = false
      @output << COLORS_OFF
      @output.flush
    end

    # Takes an answer and returns what the model should hear.
    # :nodoc:
    def receive(reply : Reply) : Msg?
      body = reply.body
      case body
      when .starts_with?("10;")
        @text = Color.parse_x11?(body[3..])
        nil
      when .starts_with?("11;")   then colors(Color.parse_x11?(body[3..]))
      when .starts_with?("?997;") then ask_colors if @active
      when .ends_with?("$y")      then mode(body)
      when .ends_with?('c')       then unanswered(@questions.shift?)
      end
    end

    # Ends question *number* if it is still open, and returns what the model should hear.
    # :nodoc:
    def give_up(number : Int32) : Msg?
      index = @questions.index { |question| question.number == number } || return
      unanswered(@questions.delete_at(index))
    end

    # Drops the open questions.
    # :nodoc:
    def forget : Nil
      @questions.clear
    end

    private def ask_colors : Nil
      ask(ASK_COLORS, nil)
    end

    private def ask(sequence : String, mode : Int32?, probe : Proc(ModeState, Nil)? = nil,
                    done : Proc(Nil)? = nil) : Nil
      @number += 1
      @questions << Question.new(@number, mode, probe, done)
      @output << sequence << ASK_END
      @output.flush
    end

    private def unanswered(question : Question?) : Msg?
      return unless question
      question.done.try(&.call)
      return unless mode = question.mode
      tell(question.probe, mode, :unknown)
    end

    private def colors(background : Color?) : Msg?
      return unless @colors && background
      told = {background, @text}
      return if told == @told
      @told = told
      ColorsMsg.new(*told)
    end

    # Reads `?mode;state$y`.
    private def mode(body : String) : Msg?
      mode, _, state = body[1..].rchop("$y").partition(';')
      mode = mode.to_i? || return
      state = state.to_i?.try { |value| ModeState.from_value?(value) } || ModeState::Unknown
      return ModeMsg.new(mode, state) unless index = @questions.index { |question| question.mode == mode }
      question = @questions[index]
      @questions[index] = question.copy_with(mode: nil)
      tell(question.probe, mode, state)
    end

    private def tell(probe : Proc(ModeState, Nil)?, mode : Int32, state : ModeState) : Msg?
      return ModeMsg.new(mode, state) unless probe
      probe.call(state)
      nil
    end
  end
end

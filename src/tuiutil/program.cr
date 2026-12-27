module TUIUtil
  # An event delivered to `Model#update`.
  abstract class Msg
  end

  # A key the user pressed.
  class KeyMsg < Msg
    getter key : Key

    def initialize(@key : Key)
    end

    def to_s(io : IO) : Nil
      @key.to_s(io)
    end
  end

  # Text pasted with bracketed paste.
  class PasteMsg < Msg
    getter text : String

    def initialize(@text : String)
    end
  end

  # A mouse button press or release, a wheel turn, or a move, at a cell counted from 0; sent when the program
  # tracks the mouse.
  class MouseMsg < Msg
    enum Button
      None
      Left
      Middle
      Right
      WheelUp
      WheelDown
      WheelLeft
      WheelRight
    end

    getter button : Button
    getter x : Int32
    getter y : Int32
    getter? release : Bool
    getter? shift : Bool
    getter? alt : Bool
    getter? ctrl : Bool
    # Whether the pointer moved, with `#button` held if the program tracks drags, or with none if it tracks hovering.
    getter? motion : Bool

    def initialize(@button : Button, @x : Int32, @y : Int32, *, @release = false, @shift = false, @alt = false,
                   @ctrl = false, @motion = false)
    end

    # Returns whether the wheel turned.
    def wheel? : Bool
      button.wheel_up? || button.wheel_down? || button.wheel_left? || button.wheel_right?
    end

    # Returns whether a button went down.
    def press? : Bool
      !release? && !motion? && !wheel? && !button.none?
    end

    # Returns the same event at column *x* and row *y*.
    def at(x : Int32, y : Int32) : MouseMsg
      MouseMsg.new(button, x, y, release: release?, shift: shift?, alt: alt?, ctrl: ctrl?, motion: motion?)
    end
  end

  # The terminal's size, sent at start and on every resize.
  class ResizeMsg < Msg
    getter width : Int32
    getter height : Int32

    def initialize(@width : Int32, @height : Int32)
    end
  end

  # The screen row of the cursor, in answer to a query.
  # :nodoc:
  class CursorMsg < Msg
    getter row : Int32

    def initialize(@row : Int32)
    end
  end

  # Tells that the terminal had its time to answer cursor query *question*.
  # :nodoc:
  class CursorLateMsg < Msg
    getter question : Int32

    def initialize(@question : Int32)
    end
  end

  # :nodoc:
  class QuitMsg < Msg
  end

  # :nodoc:
  class InterruptMsg < Msg
  end

  # :nodoc:
  class TimeoutMsg < Msg
  end

  # Carries the exception of a failed command to the loop.
  # :nodoc:
  class FailureMsg < Msg
    getter error : Exception

    def initialize(@error : Exception)
    end
  end

  # A deferred computation the program runs in its own fiber; its message, if any, goes to `Model#update`.
  alias Cmd = Proc(Msg?)

  # Asks the program to hand the terminal to *argv* and to send `#callback`'s message when it exits.
  #
  # *callback* receives whether the process exited successfully.
  class ExecMsg < Msg
    getter argv : Array(String)
    getter callback : Proc(Bool, Msg?)

    def initialize(@argv : Array(String), &@callback : Bool -> Msg?)
    end
  end

  # Ends the program normally.
  QUIT = -> { QuitMsg.new.as(Msg?) }

  # Ends the program as aborted; `Program#run` raises `TUIUtil::Aborted`.
  INTERRUPT = -> { InterruptMsg.new.as(Msg?) }

  # Returns a command that runs every one of *cmds*.
  def self.batch(cmds : Enumerable(Cmd?)) : Cmd?
    list = cmds.to_a.compact
    return nil if list.empty?
    return list.first if list.size == 1
    -> { BatchMsg.new(list).as(Msg?) }
  end

  # :ditto:
  def self.batch(*cmds : Cmd?) : Cmd?
    batch(cmds.to_a)
  end

  # Returns a command that sends the message *block* builds after *span*.
  def self.tick(span : Time::Span, &block : -> Msg?) : Cmd
    -> {
      sleep span
      block.call
    }
  end

  # :nodoc:
  class BatchMsg < Msg
    getter cmds : Array(Cmd)

    def initialize(@cmds : Array(Cmd))
    end
  end

  # An interactive component: state updated by messages and drawn as text.
  abstract class Model
    # Returns the command to run at start.
    def init : Cmd?
      nil
    end

    # Updates the state for *msg* and returns a command to run, if any.
    abstract def update(msg : Msg) : Cmd?

    # Returns the current frame.
    abstract def view : String

    # Tells the model whether it gets the keys; a `Panes` calls it when focus moves.
    def focused=(value : Bool) : Nil
    end

    # Returns the shape of the mouse pointer over the cell *x*, *y* of the view.
    def pointer_shape(x : Int32, y : Int32) : VTUtil::PointerShape
      VTUtil::PointerShape::Default
    end
  end

  # Runs programs somewhere other than the terminal, such as in a pane of a session.
  module Host
    # Runs *program*'s model until it quits.
    #
    # Raises `TUIUtil::Aborted` when it is interrupted and `TUIUtil::TimedOut` when its timeout elapses.
    abstract def run(program : Program) : Nil
  end

  # Runs a `Model` on the terminal: reads keys, redraws inline on *output* and stops on `QUIT`.
  #
  # `#run` raises `TUIUtil::Aborted` on `INTERRUPT` or SIGINT and `TUIUtil::TimedOut` when *timeout* elapses.
  # Without a terminal to read keys from it raises `TUIUtil::Error`, unless *timeout* is set, *input* is false or
  # *self_ending* tells that the model can quit without a key.
  #
  # Hooks add behaviour around the model; those of one kind run in the order they were added. A program that runs
  # through a `Host` does not call them.
  #
  # ```
  # program = TUIUtil::Program.new(model)
  # program.before_update { |msg| msg.is_a?(TUIUtil::PasteMsg) ? nil : msg }
  # program.on_error { |error| Log.error(exception: error) { "crashed" } }
  # program.run
  # ```
  class Program
    getter model : Model
    getter timeout : Time::Span
    getter? input : Bool
    getter? mouse : Bool

    @channel = Channel(Msg).new(64)
    @done = false
    # Whether the terminal reported a resize that the loop has not handled yet.
    @resized = false
    @tty : IO::FileDescriptor? = nil
    @parser = InputParser.new
    @pointer : {Int32, Int32}? = nil
    @shape = VTUtil::PointerShape::Default

    @on_start = [] of ->
    @on_stop = [] of ->
    @on_resize = [] of Int32, Int32 ->
    @before_update = [] of Msg -> Msg?
    @after_render = [] of ->
    @on_error = [] of Exception ->

    MOUSE_ON  = "\e[?1000h\e[?1006h"
    MOUSE_OFF = "\e[?1006l\e[?1000l"
    DRAG_ON   = "\e[?1002h\e[?1006h"
    DRAG_OFF  = "\e[?1006l\e[?1002l"
    # A terminal without mode 1003 stays at presses.
    HOVER_ON  = "\e[?1000h\e[?1003h\e[?1006h"
    HOVER_OFF = "\e[?1006l\e[?1003l\e[?1000l"

    # *mouse* reports button presses and the wheel as `MouseMsg`, *drag* adds moves with a button held and *hover*
    # all moves; both need *mouse*. The terminal then selects text only with shift held.
    #
    # *key_map* renames keys before the model gets them. A *host* runs the model in place of the terminal.
    def initialize(@model : Model, *, @timeout : Time::Span = Time::Span.zero, @output : IO::FileDescriptor = STDERR,
                   @alt_screen : Bool = false, @input : Bool = true, @mouse : Bool = false, @drag : Bool = false,
                   @hover : Bool = false, @self_ending : Bool = false, key_map : KeyMap? = nil, @host : Host? = nil)
      @model = key_map.wrap(@model) if key_map
    end

    # Calls *block* once the program has the terminal, before `Model#init`.
    def on_start(&block : ->) : Nil
      @on_start << block
    end

    # Calls *block* once the terminal is restored, however the program ended.
    def on_stop(&block : ->) : Nil
      @on_stop << block
    end

    # Calls *block* with the terminal's width and height at start and on every resize, before the model learns of it.
    def on_resize(&block : Int32, Int32 ->) : Nil
      @on_resize << block
    end

    # Passes every message through *block* before the model gets it.
    #
    # The model gets the message *block* returns; nil drops the message and skips the redraw.
    def before_update(&block : Msg -> Msg?) : Nil
      @before_update << block
    end

    # Calls *block* after every frame, whether or not it changed the screen.
    def after_render(&block : ->) : Nil
      @after_render << block
    end

    # Calls *block* with an exception that ends the program, once the terminal is restored; `#run` then raises it.
    #
    # With this hook an exception in a command ends the program too. `Aborted` and `TimedOut` are no errors here.
    def on_error(&block : Exception ->) : Nil
      @on_error << block
    end

    # Sends *msg* to the model from another fiber.
    def send(msg : Msg) : Nil
      @channel.send(msg) unless @done
    end

    # Returns whether only a key could end the program.
    private def endless? : Bool
      @input && !@self_ending && @timeout <= Time::Span.zero
    end

    # Returns the host that runs the model in place of the terminal, if any.
    def host : Host?
      @host
    end

    # Runs the model until it quits, on the terminal or through `#host`.
    def run : Nil
      if host = self.host
        return host.run(self)
      end
      @tty = tty = @input ? Term.open_input : nil
      raise Error.new("no terminal to read keys from") if tty.nil? && endless?
      reason = begin
        drive(tty)
      rescue error
        @on_error.each(&.call(error))
        raise error
      end
      case reason
      when :interrupt then raise Aborted.new
      when :timeout   then raise TimedOut.new
      end
    end

    # Runs the model on the terminal, restores the terminal and returns why the program ended.
    private def drive(tty : IO::FileDescriptor?) : Symbol
      renderer = Renderer.new(@output, alt_screen: @alt_screen)
      locator = MouseLocator.new(renderer)
      reason = nil
      begin
        tty.try(&.raw!)
        renderer.start
        report_mouse(true)
        Signal::WINCH.trap do
          @resized = true
          send_size(@tty)
        end
        Signal::INT.trap { @channel.send(InterruptMsg.new) }
        Signal::TERM.trap { @channel.send(InterruptMsg.new) }
        Signal::HUP.trap { @channel.send(InterruptMsg.new) }
        spawn_reader(tty) if tty
        start_timeout
        send_size(tty)
        @on_start.each(&.call)
        execute(@model.init)
        draw(renderer)
        reason = loop_messages(renderer, locator)
      ensure
        await_answer(locator)
        @done = true
        Signal::WINCH.reset
        Signal::INT.reset
        Signal::TERM.reset
        Signal::HUP.reset
        report_mouse(false)
        renderer.stop(reason == :quit ? @model.view : "")
        @tty.try do |t|
          next if t.closed?
          t.cooked!
          t.close
        end
        @on_stop.each(&.call)
      end
      reason
    end

    private def draw(renderer : Renderer) : Nil
      renderer.render(@model.view)
      @after_render.each(&.call)
    end

    private def start_timeout : Nil
      return unless @timeout > Time::Span.zero
      span = @timeout
      spawn do
        sleep span
        @channel.send(TimeoutMsg.new) unless @done
      end
    end

    # Writes *shape* when the terminal does not show it already.
    private def shape_pointer(shape : VTUtil::PointerShape) : Nil
      return if shape == @shape || !@mouse || !@tty
      @shape = shape
      @output << "\e]22;" << (shape.default? ? "" : shape.css) << "\e\\"
      @output.flush
    end

    private def report_mouse(on : Bool) : Nil
      return unless @mouse && @tty
      shape_pointer(VTUtil::PointerShape::Default) unless on
      start, stop = if @hover
                      {HOVER_ON, HOVER_OFF}
                    elsif @drag
                      {DRAG_ON, DRAG_OFF}
                    else
                      {MOUSE_ON, MOUSE_OFF}
                    end
      @output << (on ? start : stop)
      @output.flush
    end

    # Takes the answer to an open cursor query, so that it does not end up in the shell or an editor as typed text.
    # Returns the other messages that arrived meanwhile.
    private def await_answer(locator : MouseLocator) : Array(Msg)
      others = [] of Msg
      while locator.asking?
        case msg = @channel.receive
        when CursorMsg     then locator.reset
        when CursorLateMsg then locator.give_up(msg.question)
        else                    others << msg
        end
      end
      others
    end

    private def expect_answer(question : Int32) : Nil
      @parser.expect_cursor = true
      spawn do
        sleep MouseLocator::PATIENCE
        @channel.send(CursorLateMsg.new(question)) unless @done
      end
    end

    private def loop_messages(renderer : Renderer, locator : MouseLocator) : Symbol
      loop do
        msg = @channel.receive
        case msg
        when QuitMsg      then return :quit
        when InterruptMsg then return :interrupt
        when TimeoutMsg   then return :timeout
        when FailureMsg   then raise msg.error
        when BatchMsg
          msg.cmds.each { |c| execute(c) }
          next
        when ExecMsg
          others = await_answer(locator)
          spawn { others.each { |other| send(other) } } unless others.empty?
          msg = exec(msg, renderer) || next
        when ResizeMsg
          # The terminal may have reflowed the frame, even when it is back at the same size.
          renderer.invalidate if @resized
          @resized = false
          @pointer = nil
          width, height = msg.width, msg.height
          @on_resize.each(&.call(width, height))
        when MouseMsg
          msg = locator.locate(msg) { expect_answer(locator.question) } || next
        when CursorMsg
          locator.answer(msg.row).each do |held|
            update(held, renderer).try { |reason| return reason }
          end
          next
        when CursorLateMsg
          @parser.expect_cursor = false if locator.give_up(msg.question)
          next
        end
        update(msg, renderer).try { |reason| return reason }
      end
    end

    # Gives *msg* to the model and draws the result; returns why the program ends, if it does.
    private def update(msg : Msg, renderer : Renderer) : Symbol?
      @before_update.each { |hook| msg = hook.call(msg) || return nil }
      cmd = @model.update(msg)
      return :quit if cmd == QUIT
      return :interrupt if cmd == INTERRUPT
      execute(cmd)
      draw(renderer)
      @pointer = {msg.x, msg.y} if msg.is_a?(MouseMsg)
      @pointer.try { |x, y| shape_pointer(@model.pointer_shape(x, y)) }
      nil
    end

    # Releases the terminal, runs the process in the foreground, then takes the terminal back.
    private def exec(msg : ExecMsg, renderer : Renderer) : Msg?
      report_mouse(false)
      renderer.stop("")
      @tty.try do |t|
        t.cooked!
        t.close
      end
      success = begin
        status = Process.run(msg.argv[0], msg.argv[1..], input: Process::Redirect::Inherit,
          output: Process::Redirect::Inherit, error: Process::Redirect::Inherit)
        status.success?
      rescue IO::Error | File::Error
        false
      end
      if @input
        @tty = tty = Term.open_input
        tty.try(&.raw!)
        spawn_reader(tty) if tty
      end
      renderer.start
      report_mouse(true)
      draw(renderer)
      msg.callback.call(success)
    end

    private def execute(cmd : Cmd?) : Nil
      return unless cmd
      if cmd == QUIT
        @channel.send(QuitMsg.new)
        return
      end
      if cmd == INTERRUPT
        @channel.send(InterruptMsg.new)
        return
      end
      spawn do
        msg = begin
          cmd.call
        rescue error
          raise error if @on_error.empty?
          FailureMsg.new(error)
        end
        @channel.send(msg) if msg && !@done
      end
    end

    private def send_size(tty : IO::FileDescriptor?) : Nil
      size = Term.size(@output) || tty.try { |t| Term.size(t) } || {80, 24}
      @channel.send(ResizeMsg.new(size[0], size[1])) unless @done
    end

    # Reads input from *tty*, which must already be raw.
    private def spawn_reader(tty : IO::FileDescriptor) : Nil
      # Bytes typed before the terminal went raw passed the cooked line discipline, which turned enter into a
      # newline; give those back their carriage return so enter typed ahead still submits.
      cooked = Term.pending(tty)
      spawn do
        parser = @parser = InputParser.new
        Program.read_input(tty, parser, cooked) do |msgs|
          msgs.each { |m| @channel.send(m) unless @done }
          !@done
        end
      end
    end

    # How long an unfinished escape sequence waits for its rest before it counts as typed, as a lone esc.
    ESCAPE_WAIT = 50.milliseconds

    # Reads *io* until it ends or the block returns false, yielding the messages *parser* makes of each read.
    #
    # The first *cooked* bytes were typed before the terminal went raw; see `.uncook`.
    # :nodoc:
    def self.read_input(io : IO::FileDescriptor, parser : InputParser, cooked : Int32 = 0, & : Array(Msg) -> Bool) : Nil
      buf = Bytes.new(4096)
      until io.closed?
        io.read_timeout = parser.pending? ? ESCAPE_WAIT : nil
        n = begin
          io.read(buf)
        rescue IO::TimeoutError
          break unless yield parser.feed(Bytes.empty, flush: true)
          next
        rescue IO::Error
          0
        end
        break if n == 0
        cooked = Program.uncook(buf, n, cooked)
        break unless yield parser.feed(buf[0, n], flush: false)
      end
    end

    # Turns newlines back into carriage returns in the first *cooked* of *n* bytes in *buf*, and returns how many
    # cooked bytes remain after them.
    # :nodoc:
    def self.uncook(buf : Bytes, n : Int32, cooked : Int32) : Int32
      return 0 if cooked <= 0
      span = Math.min(n, cooked)
      span.times { |i| buf[i] = '\r'.ord.to_u8 if buf[i] == '\n'.ord.to_u8 }
      cooked - span
    end
  end
end

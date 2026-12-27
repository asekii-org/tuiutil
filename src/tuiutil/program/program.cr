module TUIUtil
  # An event delivered to `Model#update`.
  abstract class Msg
  end

  # Marks messages that ask something of the program; the model never gets them.
  # :nodoc:
  module HostRequest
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

  # An event at a cell counted from 0: `MouseMsg`, `DragMsg` or `DragGestureMsg`.
  abstract class PointerMsg < Msg
    abstract def x : Int32
    abstract def y : Int32

    # Returns the same event at another cell.
    abstract def at(x : Int32, y : Int32) : PointerMsg
  end

  # A mouse button press or release, a wheel turn, or a move, at a cell counted from 0; sent when the program
  # tracks the mouse.
  class MouseMsg < PointerMsg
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

    # Returns the direction the wheel turned as columns and lines, each -1, 0 or 1. Shift turns it sideways.
    def wheel_steps : {Int32, Int32}
      case button
      when .wheel_up?    then shift? ? {-1, 0} : {0, -1}
      when .wheel_down?  then shift? ? {1, 0} : {0, 1}
      when .wheel_left?  then {-1, 0}
      when .wheel_right? then {1, 0}
      else                    {0, 0}
      end
    end

    # Returns the lines the wheel turned, -1, 0 or 1, whether or not shift is held.
    def wheel_lines : Int32
      button.wheel_up? ? -1 : button.wheel_down? ? 1 : 0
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

  # The terminal gained or lost focus; sent when the program asks for it.
  class FocusMsg < Msg
    getter? focused : Bool

    def initialize(@focused : Bool)
    end
  end

  # Asks the program to print text above its inline frame; see `TUIUtil.print_above`.
  # :nodoc:
  class PrintMsg < Msg
    include HostRequest

    getter text : String

    def initialize(@text : String)
    end
  end

  # Asks the program to change screens; see `TUIUtil.alt_screen`.
  # :nodoc:
  class ScreenMsg < Msg
    include HostRequest

    getter? alt : Bool

    def initialize(@alt : Bool)
    end
  end

  # Asks the program to stop until the shell continues it; see `SUSPEND`.
  # :nodoc:
  class SuspendMsg < Msg
    include HostRequest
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
    include HostRequest

    getter argv : Array(String)
    getter callback : Proc(Bool, Msg?)

    def initialize(@argv : Array(String), &@callback : Bool -> Msg?)
    end
  end

  # Ends the program normally.
  QUIT = -> { QuitMsg.new.as(Msg?) }

  # Ends the program as aborted; `Program#run` raises `TUIUtil::Aborted`.
  INTERRUPT = -> { InterruptMsg.new.as(Msg?) }

  # Suspends the program as ctrl+z does in cooked mode, with the terminal restored until it continues. Raw mode sends
  # ctrl+z as a key, so the model returns this for it.
  SUSPEND = -> { SuspendMsg.new.as(Msg?) }

  # Returns a command that prints *text* above the inline frame, into the terminal's history.
  def self.print_above(text : String) : Cmd
    -> { PrintMsg.new(text).as(Msg?) }
  end

  # Returns a command that moves the program to the alternate screen, or back inline when *on* is false. The model
  # gets a `ResizeMsg` afterwards.
  def self.alt_screen(on : Bool) : Cmd
    -> { ScreenMsg.new(on).as(Msg?) }
  end

  # Returns a command that runs every one of *cmds*.
  def self.batch(cmds : Enumerable(Cmd?)) : Cmd?
    list = [] of Cmd
    cmds.each { |cmd| list << cmd if cmd }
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

    # Returns the current frame. A program calls it once for messages that arrive together, not after each one.
    abstract def view : String

    # Tells the model whether it gets the keys; a `Panes` calls it when focus moves.
    def focused=(value : Bool) : Nil
    end

    # Returns the shape of the mouse pointer over the cell *x*, *y* of the view.
    def pointer_shape(x : Int32, y : Int32) : VTUtil::PointerShape
      VTUtil::PointerShape::Default
    end

    # Returns the text cursor to show on the view, or nil to hide it.
    def text_cursor : TextCursor?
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
    @session : Session
    @status : Status
    @parser = InputParser.new
    # When the oldest change that no frame shows was made, nil when the frame is up to date.
    @stale : Time::Instant? = nil
    # The number of the last terminal query that has a time limit.
    @timed = 0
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
    # *focus* sends a `FocusMsg` when the terminal gains or loses focus. *max_height* limits the rows of an inline
    # frame; the model's `ResizeMsg` then has at most that height.
    #
    # *drops* takes drags from other windows as `DragMsg` and *drag_out* reports the start of a drag as
    # `DragGestureMsg`; neither needs *mouse*. See `DragDrop`.
    #
    # *colors* sends the terminal's colors as a `ColorsMsg`, at start and when they change.
    #
    # *key_map* renames keys before the model gets them. A *host* runs the model in place of the terminal.
    def initialize(@model : Model, *, @timeout : Time::Span = Time::Span.zero, @output : IO::FileDescriptor = STDERR,
                   @alt_screen : Bool = false, @input : Bool = true, @mouse : Bool = false, @drag : Bool = false,
                   @hover : Bool = false, @self_ending : Bool = false, focus : Bool = false,
                   drops : Bool = false, drag_out : Bool = false, colors : Bool = false,
                   @max_height : Int32? = nil, key_map : KeyMap? = nil, @host : Host? = nil)
      @session = Session.new(@output, alt_screen: @alt_screen, input: @input, mouse: @mouse, drag: @drag,
        hover: @hover, focus: focus,
        drops: drops, drag_out: drag_out, colors: colors, max_height: @max_height)
      @status = Status.new(@output, Term.tty?(@output))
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

    # Calls *block* after every frame, whether or not it changed the screen. One frame can show several messages.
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
      raise Error.new("no terminal to read keys from") if @session.connect.nil? && endless?
      reason = begin
        drive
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
    private def drive : Symbol
      renderer = @session.renderer
      locator = MouseLocator.new(renderer)
      reason = nil
      begin
        @session.start
        time_queries
        Signal::WINCH.trap do
          @resized = true
          send_size
        end
        trap_suspend
        Signal::INT.trap { @channel.send(InterruptMsg.new) }
        Signal::TERM.trap { @channel.send(InterruptMsg.new) }
        Signal::HUP.trap { @channel.send(InterruptMsg.new) }
        spawn_reader
        start_timeout
        send_size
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
        Signal::TSTP.reset
        shape_pointer(VTUtil::PointerShape::Default)
        @status.stop
        @session.stop(reason == :quit ? @model.view : "")
        @on_stop.each(&.call)
      end
      reason
    end

    private def draw(renderer : Renderer) : Nil
      @stale = nil
      renderer.render(@model.view, @model.text_cursor)
      @after_render.each(&.call)
      @pointer.try { |x, y| shape_pointer(@model.pointer_shape(x, y)) }
    end

    # Draws the changes no frame shows yet, if there are any.
    private def catch_up(renderer : Renderer) : Nil
      draw(renderer) if @stale
    end

    # How long messages that keep coming can hold back a frame.
    FRAME_WAIT = 16.milliseconds

    # Returns the next message. Those that already wait come before the frame, so that a burst is drawn once.
    private def next_message(renderer : Renderer) : Msg
      if (stale = @stale) && Time.instant - stale < FRAME_WAIT
        select
        when msg = @channel.receive
          return msg
        else
          # Nothing waits.
        end
      end
      catch_up(renderer)
      @channel.receive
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
      return if shape == @shape || !@mouse || !@session.tty
      @shape = shape
      @output << "\e]22;" << (shape.default? ? "" : shape.css) << "\e\\"
      @output.flush
    end

    # Takes the answers to open queries, so that they do not end up in the shell or an editor as typed text. Returns the
    # other messages that arrived meanwhile.
    private def await_answer(locator : MouseLocator) : Array(Msg)
      others = [] of Msg
      while locator.asking? || @session.queries.pending?
        case msg = @channel.receive
        when Queries::Reply, Queries::LateMsg
          query_answer(msg).try { |answer| others << answer }
        when CursorMsg     then locator.reset
        when CursorLateMsg then locator.give_up(msg.question)
        else                    others << msg
        end
      end
      others
    end

    # Gives the terminal limited time to answer the latest query.
    private def time_queries : Nil
      number = @session.queries.number
      return if number == @timed
      @timed = number
      spawn do
        sleep Queries::PATIENCE
        @channel.send(Queries::LateMsg.new(number)) unless @done
      end
    end

    # Takes an answer of the terminal, or its absence, and returns what the model should hear.
    private def query_answer(msg : Queries::Reply | Queries::LateMsg) : Msg?
      queries = @session.queries
      case msg
      in Queries::Reply
        # A new color scheme makes for another question.
        queries.receive(msg).tap { time_queries }
      in Queries::LateMsg
        queries.give_up(msg.number)
      end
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
        msg = next_message(renderer)
        msg = drag_drop(msg) || next
        case msg
        when QuitMsg      then return :quit
        when InterruptMsg then return :interrupt
        when TimeoutMsg   then return :timeout
        when FailureMsg   then raise msg.error
        when BatchMsg
          msg.cmds.each { |c| execute(c) }
          next
        when ExecMsg
          catch_up(renderer)
          settle(locator)
          msg = exec(msg, renderer) || next
        when SuspendMsg
          catch_up(renderer)
          settle(locator)
          suspend
          msg = resize(size_msg, renderer)
        when ScreenMsg
          next if msg.alt? == renderer.alt_screen?
          catch_up(renderer)
          settle(locator)
          renderer.alt_screen = msg.alt?
          msg = resize(size_msg, renderer)
        when PrintMsg
          catch_up(renderer)
          renderer.print_above(msg.text)
          next
        when Status::Request
          msg.perform(@status)
          next
        when AskClipboardMsg
          ask_clipboard
          next
        when Queries::Request
          if @session.tty
            @session.queries.ask_mode(msg.mode)
            time_queries
            next
          end
          msg = ModeMsg.new(msg.mode, :unknown)
        when Queries::Reply, Queries::LateMsg
          msg = query_answer(msg) || next
        when ResizeMsg
          resize(msg, renderer)
        when PointerMsg
          msg = locator.locate(msg) { expect_answer(locator.question) } || next
        when CursorMsg
          locator.answer(msg.row).each do |held|
            update(held).try { |reason| return reason }
          end
          next
        when CursorLateMsg
          @parser.expect_cursor = false if locator.give_up(msg.question)
          next
        end
        update(msg).try { |reason| return reason }
      end
    end

    # Closes open queries before the terminal changes hands, and sends on what arrived meanwhile.
    private def settle(locator : MouseLocator) : Nil
      others = await_answer(locator)
      spawn { others.each { |other| send(other) } } unless others.empty?
    end

    private def resize(msg : ResizeMsg, renderer : Renderer) : ResizeMsg
      # The terminal may have reflowed the frame, even when it is back at the same size.
      renderer.invalidate if @resized
      @resized = false
      @pointer = nil
      width, height = msg.width, msg.height
      @on_resize.each(&.call(width, height))
      msg
    end

    # Handles what concerns only the drag protocol and returns what the model should hear.
    private def drag_drop(msg : Msg) : Msg?
      case msg
      when DragDrop::Report  then @session.drag_drop.receive(msg.body)
      when DragDrop::Request then msg.perform(@session.drag_drop) if @session.tty
      else                        msg
      end
    end

    private def ask_clipboard : Nil
      return unless @session.tty
      @parser.expect_clipboard = true
      @output << Clipboard::ASK
      @output.flush
    end

    private def trap_suspend : Nil
      Signal::TSTP.trap { @channel.send(SuspendMsg.new) }
    end

    # Restores the terminal, stops the process group as the shell expects of a job, and takes the terminal back once
    # it continues.
    private def suspend : Nil
      release
      Signal::TSTP.reset
      Process.signal(Signal::TSTP, 0)
      trap_suspend
      take
    end

    private def release : Nil
      shape_pointer(VTUtil::PointerShape::Default)
      @status.hide
      @session.stop
    end

    private def take : Nil
      @session.start
      time_queries
      @status.show
      spawn_reader
    end

    # Gives *msg* to the model, whose view is drawn later; returns why the program ends, if it does.
    private def update(msg : Msg) : Symbol?
      @before_update.each { |hook| msg = hook.call(msg) || return nil }
      cmd = @model.update(msg)
      return :quit if cmd == QUIT
      return :interrupt if cmd == INTERRUPT
      execute(cmd)
      @stale ||= Time.instant
      @pointer = {msg.x, msg.y} if msg.is_a?(MouseMsg)
      nil
    end

    # Releases the terminal, runs the process in the foreground, then takes the terminal back.
    private def exec(msg : ExecMsg, renderer : Renderer) : Msg?
      release
      success = begin
        status = Process.run(msg.argv[0], msg.argv[1..], input: Process::Redirect::Inherit,
          output: Process::Redirect::Inherit, error: Process::Redirect::Inherit)
        status.success?
      rescue IO::Error | File::Error
        false
      end
      take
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

    private def send_size : Nil
      @channel.send(size_msg) unless @done
    end

    private def size_msg : ResizeMsg
      width, height = Term.size(@output) || @session.tty.try { |tty| Term.size(tty) } || {80, 24}
      if (max = @max_height) && !@session.renderer.alt_screen?
        height = Math.min(height, max)
      end
      ResizeMsg.new(width, height)
    end

    # Reads input from the session's terminal, which must already be raw.
    private def spawn_reader : Nil
      return unless tty = @session.tty
      # Bytes typed before the terminal went raw passed the cooked line discipline, which turned enter into a
      # newline; give those back their carriage return so enter typed ahead still submits.
      cooked = @session.cooked
      parser = @parser = InputParser.new
      parser.expect_drag_drop = @session.drag_drop.enabled?
      parser.expect_replies = true
      spawn do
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

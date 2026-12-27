module TUIUtil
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
    # *pastes* lists the MIME types the user can paste besides text, in terminals that speak kitty's clipboard protocol.
    # A paste brings the first of them that is on offer, as a `ClipboardDataMsg`, and otherwise text as a `PasteMsg`;
    # list `text/plain` to prefer it to what follows.
    #
    # *key_map* renames keys before the model gets them. A *host* runs the model in place of the terminal.
    def initialize(@model : Model, *, @timeout : Time::Span = Time::Span.zero, @output : IO::FileDescriptor = STDERR,
                   @alt_screen : Bool = false, @input : Bool = true, @mouse : Bool = false, @drag : Bool = false,
                   @hover : Bool = false, @self_ending : Bool = false, focus : Bool = false,
                   drops : Bool = false, drag_out : Bool = false, colors : Bool = false,
                   pastes : Array(String) = [] of String, @max_height : Int32? = nil,
                   key_map : KeyMap? = nil, @host : Host? = nil)
      @session = Session.new(@output, alt_screen: @alt_screen, input: @input, mouse: @mouse, drag: @drag,
        hover: @hover, focus: focus,
        drops: drops, drag_out: drag_out, colors: colors, pastes: pastes, max_height: @max_height)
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
        await_answer(locator).each { |msg| finish(msg) }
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

    # Completes a write to the clipboard, which would be lost when the program ends.
    private def finish(msg : Msg) : Nil
      msg.cmd.call if msg.is_a?(Clipboard::DesktopMsg) && msg.write?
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
      @session.clipboard.take.try { |msg| return msg }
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
      clipboard = @session.clipboard
      # The clipboard's answer has no time limit of its own, since the terminal may have asked the user.
      deadline = Time.instant + Queries::PATIENCE
      loop do
        while answer = clipboard.take
          others << answer
        end
        break unless locator.asking? || @session.queries.pending? || clipboard.pending?
        left = clipboard.pending? ? Math.max(deadline - Time.instant, Time::Span.zero) : Queries::PATIENCE
        select
        when msg = @channel.receive
          case msg
          when Queries::Reply, Queries::LateMsg
            query_answer(msg).try { |answer| others << answer }
            deadline = Time.instant + Queries::PATIENCE
          when Clipboard::Report
            clipboard.receive(msg.body)
            deadline = Time.instant + Queries::PATIENCE
          when CursorMsg     then locator.reset
          when CursorLateMsg then locator.give_up(msg.question)
          else                    others << msg
          end
        when timeout(left)
          clipboard.give_up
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
        msg = exchange(msg) || next
        case msg
        when QuitMsg      then return :quit
        when InterruptMsg then return :interrupt
        when TimeoutMsg   then return :timeout
        when FailureMsg   then raise msg.error
        when BatchMsg
          msg.cmds.each { |c| execute(c) }
          next
        when Clipboard::DesktopMsg
          execute(msg.cmd)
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

    # Handles what concerns only the drag and clipboard protocols and returns what the model should hear.
    private def exchange(msg : Msg) : Msg?
      case msg
      when DragDrop::Report   then @session.drag_drop.receive(msg.body)
      when DragDrop::Request  then msg.perform(@session.drag_drop) if @session.tty
      when Clipboard::Report  then clipboard(&.receive(msg.body))
      when Clipboard::Request then clipboard { |client| msg.perform(client) }
      when AskClipboardMsg    then clipboard(&.ask)
      else                         msg
      end
    end

    # Yields the clipboard, whose answers `#next_message` takes.
    private def clipboard(& : Clipboard::Client ->) : Nil
      yield @session.clipboard
      # The first request asks whether the terminal speaks the protocol.
      time_queries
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

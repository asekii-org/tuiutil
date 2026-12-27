module TUIUtil
  # Holds the terminal in raw mode for drawing and reading keys, and restores it.
  #
  # `Program` uses one; use it directly for a loop of your own.
  #
  # ```
  # TUIUtil::Session.open(mouse: true) do |session|
  #   session.renderer.render("press q")
  #   session.each_message { |msg| break if msg.to_s == "q" }
  # end
  # ```
  class Session
    FOCUS_ON  = "\e[?1004h"
    FOCUS_OFF = "\e[?1004l"
    # Asks which reports of the kitty keyboard protocol are on.
    private ASK_KEYS = "\e[?u"

    getter renderer : Renderer
    # The terminal's side of drags to and from other windows.
    getter drag_drop : DragDrop::Client
    # The terminal's clipboard.
    getter clipboard : Clipboard::Client
    # Desktop notifications with buttons and answers.
    getter notifications : Notifications::Client
    # What the terminal is asked about itself.
    getter queries : Queries
    # The terminal keys are read from, nil without one.
    getter tty : IO::FileDescriptor?
    # How many bytes were typed before the terminal went raw.
    # :nodoc:
    getter cooked = 0
    getter? started = false
    # :nodoc:
    getter? key_events : Bool

    # *mouse* reports presses and the wheel, *drag* adds moves with a button held, *hover* all moves; both need
    # *mouse*. *focus* reports a `FocusMsg` when the terminal gains or loses focus. *drops* takes
    # drags from other windows and *drag_out* lets the user drag things to them; see `DragDrop`. *colors* reports the
    # terminal's colors as a `ColorsMsg`, at start and when they change. *pastes* lists the MIME types that can be pasted
    # besides text; see `Program.new`. *key_events* reports releases and modifier keys.
    # *max_height* limits the rows of an inline frame.
    def initialize(@output : IO::FileDescriptor = STDERR, *, alt_screen : Bool = false, @input : Bool = true,
                   @mouse : Bool = false, @drag : Bool = false, @hover : Bool = false, @focus : Bool = false,
                   drops : Bool = false, drag_out : Bool = false, colors : Bool = false,
                   pastes : Array(String) = [] of String, @key_events : Bool = false,
                   max_height : Int32? = nil)
      @renderer = Renderer.new(@output, alt_screen: alt_screen, max_height: max_height, key_events: @key_events)
      @drag_drop = DragDrop::Client.new(@output, drops: drops, drag_out: drag_out)
      @queries = Queries.new(@output, colors: colors)
      @clipboard = Clipboard::Client.new(@output, @queries, pastes: pastes)
      @notifications = Notifications::Client.new(@output, @queries, Term.tty?(@output))
    end

    # Takes the terminal, yields the session and restores the terminal however the block ends. SIGINT, SIGTERM and
    # SIGHUP restore it too before they end the process.
    #
    # Raises `TUIUtil::Error` when *input* is set and there is no terminal to read from.
    def self.open(output : IO::FileDescriptor = STDERR, *, input : Bool = true, **options, & : Session ->) : Nil
      session = new(output, **options, input: input)
      raise Error.new("no terminal to read keys from") if session.connect.nil? && input
      signals = {Signal::INT, Signal::TERM, Signal::HUP}
      begin
        signals.each do |signal|
          signal.trap do
            session.stop
            signal.reset
            Process.signal(signal, Process.pid)
          end
        end
        session.start
        yield session
      ensure
        session.stop
        signals.each(&.reset)
      end
    end

    # Opens the terminal to read from without changing its mode, and returns it.
    def connect : IO::FileDescriptor?
      return nil unless @input
      tty = @tty
      return tty if tty && !tty.closed?
      @tty = Term.open_input
    end

    # Takes the terminal: raw mode, hidden cursor and the reports asked for.
    def start : Nil
      return if @started
      @started = true
      tty = connect
      tty.try(&.raw!)
      @cooked = tty ? Term.pending(tty) : 0
      @renderer.start
      report(true)
    end

    # Restores the terminal, leaving *view* as the last inline frame.
    def stop(view : String = "") : Nil
      return unless @started
      @started = false
      report(false)
      quiet_keys
      drain
      @renderer.stop(view)
    ensure
      if tty = @tty
        @tty = nil
        unless tty.closed?
          tty.cooked!
          tty.close
        end
      end
    end

    # Yields every message read from the terminal until it closes.
    def each_message(& : Msg ->) : Nil
      return unless tty = @tty
      parser = InputParser.new
      parser.expect_drag_drop = @drag_drop.enabled?
      parser.expect_replies = true
      parser.key_events = @key_events
      Program.read_input(tty, parser, @cooked) do |msgs|
        msgs.each do |msg|
          msg = msg.is_a?(Queries::Reply) ? @queries.receive(msg) : exchange(msg)
          yield msg if msg
          while answer = take
            answer = answer.cmd.call if answer.is_a?(Clipboard::DesktopMsg)
            yield answer if answer
          end
        end
        @started
      end
    end

    # Ends the reports of releases before the terminal changes hands. The question tells when the last one has arrived,
    # as that of the key that ended the program can still be on its way.
    # :nodoc:
    def quiet_keys : Nil
      return unless @key_events && @tty && @renderer.keys? && @renderer.keys_off
      @queries.ask("") { }
    end

    # Handles what concerns only drags, the clipboard or notifications, and returns what the model should hear. `#take`
    # returns further messages.
    # :nodoc:
    def exchange(msg : Msg) : Msg?
      case msg
      when DragDrop::Report       then return @drag_drop.receive(msg.body)
      when DragDrop::Request      then return (msg.perform(@drag_drop) if @tty)
      when Clipboard::Report      then @clipboard.receive(msg.body)
      when Clipboard::Request     then msg.perform(@clipboard)
      when AskClipboardMsg        then @clipboard.ask
      when Notifications::Report  then @notifications.receive(msg.body)
      when Notifications::Request then msg.perform(@notifications)
      else                             return msg
      end
      nil
    end

    # Returns the next message the clipboard or a notification has for the model.
    # :nodoc:
    def take : Msg?
      @clipboard.take || @notifications.take
    end

    # Returns whether answers about the clipboard or notifications are due.
    # :nodoc:
    def awaiting? : Bool
      @clipboard.pending? || @notifications.pending?
    end

    # Stops waiting for these answers.
    # :nodoc:
    def give_up : Nil
      @clipboard.give_up
      @notifications.give_up
    end

    private def answers_due? : Bool
      @queries.pending? || awaiting?
    end

    # Reads the answers still on their way, so that the shell does not get them as typed text.
    private def drain : Nil
      return unless (tty = @tty) && answers_due?
      parser = InputParser.new
      parser.expect_replies = true
      buffer = Bytes.new(4096)
      deadline = Time.instant + Queries::PATIENCE
      while answers_due? && (left = deadline - Time.instant) > Time::Span.zero
        tty.read_timeout = left
        count = tty.read(buffer)
        break if count == 0
        parser.feed(buffer[0, count], flush: false).each do |msg|
          msg.is_a?(Queries::Reply) ? @queries.receive(msg) : exchange(msg)
          # Data can take longer than a plain answer.
          deadline = Time.instant + Queries::PATIENCE if msg.is_a?(Clipboard::Report)
        end
      end
    rescue IO::Error
      # The terminal is silent or gone.
    ensure
      @queries.forget
      @clipboard.forget
      @notifications.forget
    end

    private def report(on : Bool) : Nil
      return unless @tty
      if @mouse
        start, stop = if @hover
                        {Program::HOVER_ON, Program::HOVER_OFF}
                      elsif @drag
                        {Program::DRAG_ON, Program::DRAG_OFF}
                      else
                        {Program::MOUSE_ON, Program::MOUSE_OFF}
                      end
        @output << (on ? start : stop)
      end
      @output << (on ? FOCUS_ON : FOCUS_OFF) if @focus
      on ? @drag_drop.announce : @drag_drop.withdraw
      on ? @clipboard.announce : @clipboard.withdraw
      on ? @notifications.announce : @notifications.recall
      on ? @queries.announce : @queries.withdraw
      # The parser reads the answer.
      @queries.ask(ASK_KEYS) { } if on && @key_events && @renderer.keys?
      @output.flush
    end
  end
end

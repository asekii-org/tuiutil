module TUIUtil
  # Waits for a span, and can be restarted or stopped while it waits.
  #
  # ```
  # timer = TUIUtil::Timer.new
  # cmd = timer.start(300.milliseconds) # on every key, to search once typing pauses
  # search if timer.handle(msg).fired?
  # ```
  class Timer
    enum Result
      # The message was not for this timer, or came from an earlier start.
      Ignored
      # The span is over.
      Fired
    end

    # Ends the span of one `Timer`. Subclass it to tell the ticks of your own component apart.
    class TickMsg < Msg
      # :nodoc:
      getter owner : Timer
      # :nodoc:
      getter tag : Int32

      # :nodoc:
      def initialize(@owner : Timer, @tag : Int32)
      end
    end

    getter? running = false

    @tag = 0

    # Returns the command that waits for *span*, and drops an earlier start. The message is of class *type*.
    def start(span : Time::Span, type : TickMsg.class = TickMsg) : Cmd
      @running = true
      @tag &+= 1
      tag = @tag
      TUIUtil.tick(span) { type.new(self, tag).as(Msg?) }
    end

    # Stops waiting.
    def stop : Nil
      @running = false
    end

    # Handles the end of the span. Start the timer again to repeat.
    def handle(msg : Msg) : Result
      return Result::Ignored unless @running && msg.is_a?(TickMsg) && msg.owner.same?(self) && msg.tag == @tag
      @running = false
      Result::Fired
    end
  end
end

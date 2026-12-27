module TUIUtil
  # Counts presses of one key that follow each other quickly, as for a double press of esc.
  #
  # Repeats of a held key do not count in a program with `key_events: true`. Without it, terminals report them as
  # presses.
  #
  # ```
  # cancel_all if msg.is_a?(TUIUtil::KeyMsg) && msg.key.matches?("esc") && counter.press(msg) == 2
  # ```
  class KeyCounter
    # The longest time between two presses that count together.
    getter interval : Time::Span

    @last : {String, Time::Instant}? = nil
    @count = 0

    def initialize(@interval : Time::Span = ClickCounter::INTERVAL)
    end

    # Records a press and returns how many of the same key came in a row, from 1. Returns 0 for a repeat.
    def press(msg : KeyMsg) : Int32
      return 0 if msg.repeat?
      name = msg.key.to_s
      now = Time.instant
      last = @last
      @last = {name, now}
      @count = last && last[0] == name && now - last[1] < @interval ? @count + 1 : 1
    end

    # Starts over, so that the next press is the first.
    def reset : Nil
      @last = nil
      @count = 0
    end
  end
end

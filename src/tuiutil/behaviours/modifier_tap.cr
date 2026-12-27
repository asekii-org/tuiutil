module TUIUtil
  # Tells when a modifier key is pressed and let go alone, as alt for a menu or shift twice for a search.
  #
  # It needs a program with `key_events: true` and a terminal that reports modifier keys; elsewhere nothing happens.
  # Pass it every message, since a key or click in between makes the modifier part of something else.
  #
  # ```
  # tap = TUIUtil::ModifierTap.new
  # search if tap.handle(msg).tapped? && tap.modifier.try(&.shift?) && tap.count == 2
  # ```
  class ModifierTap
    enum Result
      # The message was not about a modifier alone.
      Ignored
      # A modifier went down.
      Started
      # The modifier was let go, with nothing in between.
      Tapped
      # Something else came in between.
      Cancelled
    end

    # The modifier last pressed.
    getter modifier : ModifierMsg::Modifier? = nil
    # How often it was tapped in quick succession; 0 before the first tap.
    getter count = 0

    @down = false
    @last : Time::Instant? = nil

    # *interval* is the longest time between two taps that count together, and the longest a tap may take.
    def initialize(@interval : Time::Span = ClickCounter::INTERVAL)
    end

    # Updates the tap for *msg*.
    def handle(msg : Msg) : Result
      case msg
      when ModifierMsg
        msg.release? ? release(msg.modifier) : press(msg.modifier)
      when KeyMsg, PasteMsg
        cancel
      when MouseMsg
        msg.motion? ? Result::Ignored : cancel
      when FocusMsg
        msg.focused? ? Result::Ignored : cancel
      else
        Result::Ignored
      end
    end

    private def press(modifier : ModifierMsg::Modifier) : Result
      # A second modifier makes a combination.
      return cancel if @down
      @count = 0 unless modifier == @modifier && recent?
      @modifier = modifier
      @down = true
      @last = Time.instant
      Result::Started
    end

    private def release(modifier : ModifierMsg::Modifier) : Result
      return Result::Ignored unless @down && modifier == @modifier
      return cancel unless recent?
      @down = false
      @last = Time.instant
      @count += 1
      Result::Tapped
    end

    private def cancel : Result
      result = @down ? Result::Cancelled : Result::Ignored
      @down = false
      @last = nil
      @count = 0
      result
    end

    private def recent? : Bool
      @last.try { |last| Time.instant - last < @interval } || false
    end
  end
end

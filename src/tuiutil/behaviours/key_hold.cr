require "./timer"

module TUIUtil
  # Tells a tap of a key from holding it.
  #
  # It needs a program with `key_events: true`. In terminals that do not report releases every press is a tap, so offer
  # what holding does in another way too.
  #
  # ```
  # hold = TUIUtil::KeyHold.new("space")
  # cmd = hold.update(msg) do |gesture|
  #   case gesture
  #   when .tapped?   then toggle
  #   when .held?     then start_talking
  #   when .released? then stop_talking
  #   end
  # end
  # ```
  class KeyHold
    enum Gesture
      # The key was let go soon, or another key was pressed meanwhile.
      Tapped
      # The key has been down for the span.
      Held
      # The key was let go after `Held`, or the terminal lost focus.
      Released
    end

    private enum State
      Up
      Waiting
      Held
    end

    # Ends the span of one `KeyHold`.
    class TickMsg < Timer::TickMsg
    end

    getter span : Time::Span

    @name : String
    @state = State::Up
    @timer = Timer.new

    # Watches the key *name*, named as in `Keys#bind`; *span* is how long it must be down to count as held.
    #
    # Raises `ArgumentError` for an unknown key.
    def initialize(name : String, *, @span : Time::Span = 400.milliseconds)
      key = Key.parse(name) || raise ArgumentError.new("unknown key #{name.inspect}")
      @name = key.to_s
    end

    # Yields the gesture *msg* completes, if any, and returns the command that waits for the span. Pass it every
    # message.
    def update(msg : Msg, & : Gesture ->) : Cmd?
      gesture, cmd = step(msg)
      yield gesture if gesture
      cmd
    end

    # Returns whether the key is held, after `Gesture::Held`.
    def held? : Bool
      @state.held?
    end

    private def step(msg : Msg) : {Gesture?, Cmd?}
      case msg
      when KeyMsg        then return press(msg)
      when KeyReleaseMsg then return {release, nil} if msg.key.to_s == @name
      when FocusMsg      then return {held? ? release : cancel, nil} unless msg.focused?
      else
        if @timer.handle(msg).fired?
          @state = State::Held
          return {Gesture::Held, nil}
        end
      end
      {nil, nil}
    end

    private def press(msg : KeyMsg) : {Gesture?, Cmd?}
      if msg.key.to_s != @name
        return {@state.waiting? ? release : nil, nil}
      end
      return {nil, nil} if msg.repeat?
      return {Gesture::Tapped, nil} unless msg.release_follows?
      @state = State::Waiting
      {nil, @timer.start(@span, TickMsg)}
    end

    private def release : Gesture?
      state = @state
      cancel
      case state
      in .up?      then nil
      in .waiting? then Gesture::Tapped
      in .held?    then Gesture::Released
      end
    end

    private def cancel : Nil
      @state = State::Up
      @timer.stop
    end
  end
end

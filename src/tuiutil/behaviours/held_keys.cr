module TUIUtil
  # Knows which keys are held down, for chords and for keys that act while held.
  #
  # It needs a program with `key_events: true` and a terminal that reports releases; elsewhere no key counts as held.
  # With `focus: true` it lets go of all keys when the terminal loses focus, since their releases go elsewhere.
  #
  # ```
  # held = TUIUtil::HeldKeys.new
  # held.handle(msg)
  # move_left if held.held?("a")
  # jump if held.held?("a", "space")
  # ```
  class HeldKeys
    enum Result
      # The message changed nothing.
      Ignored
      # A key went down.
      Pressed
      # A key was let go.
      Released
      # The terminal lost focus while keys were held.
      Cleared
    end

    @keys = {} of String => Key

    # Updates the held keys for *msg*.
    def handle(msg : Msg) : Result
      case msg
      when KeyMsg
        return Result::Ignored if !msg.release_follows? || @keys.has_key?(msg.key.code)
        @keys[msg.key.code] = msg.key
        Result::Pressed
      when KeyReleaseMsg
        @keys.delete(msg.key.code) ? Result::Released : Result::Ignored
      when FocusMsg
        return Result::Ignored if msg.focused? || @keys.empty?
        clear
        Result::Cleared
      else
        Result::Ignored
      end
    end

    # Returns whether all of the keys *codes* are held. A code is a key's name without modifiers, as in `Key#code`, so
    # `a` is held with shift too.
    def held?(*codes : String) : Bool
      codes.all? { |code| @keys.has_key?(code) }
    end

    # Returns the held keys, the one held longest first.
    def keys : Array(Key)
      @keys.values
    end

    # Lets go of all keys.
    def clear : Nil
      @keys.clear
    end
  end
end

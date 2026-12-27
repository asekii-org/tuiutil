module TUIUtil
  # Names the actions of a component and the keys that trigger them.
  #
  # A sequence is one key, or several separated by spaces that are pressed one after the other.
  #
  # ```
  # keys = TUIUtil::Keys(Symbol).new
  # keys.bind(:down, "down", "j", help: "down")
  # keys.bind(:top, "home", "g g", help: "top")
  # case keys.handle(msg)
  # when :down then selection.move(1)
  # when :top  then selection.first
  # end
  # ```
  class Keys(T)
    # What a help line says about an action.
    record Help, keys : String, text : String

    private record Binding(T), action : T, sequences : Array(Array(String)), help : Help

    @bindings = [] of Binding(T)
    @disabled = Set(T).new
    @typed = [] of String

    # Triggers *action* with each of *sequences*.
    #
    # *help* describes the action and *label* names its keys there, by default the first sequence.
    # Raises `ArgumentError` for an unknown key and for a sequence that is, starts or continues another.
    def bind(action : T, *sequences : String, help : String = "", label : String? = nil) : Nil
      raise ArgumentError.new("no keys given") if sequences.empty?
      added = [] of Array(String)
      sequences.each do |text|
        sequence = parse(text)
        check(sequence, text, added)
        added << sequence
      end
      @bindings << Binding(T).new(action, added, Help.new(label || added[0].join(' '), help))
    end

    # Returns the action *msg* triggers, or nil.
    #
    # After the first keys of a longer sequence it returns nil and `#pending?` is true. A key that does not continue
    # the sequence starts over.
    def handle(msg : Msg) : T?
      return nil unless msg.is_a?(KeyMsg)
      key = msg.key.to_s
      continued = !@typed.empty?
      @typed << key
      found = lookup
      if found.nil? && !pending? && continued
        @typed << key
        found = lookup
      end
      found.try(&.action)
    end

    # Returns whether the keys so far start a longer sequence.
    def pending? : Bool
      !@typed.empty?
    end

    # Forgets the keys of an unfinished sequence.
    def reset : Nil
      @typed.clear
    end

    # Lets the keys of *action* trigger it again.
    def enable(action : T) : Nil
      @disabled.delete(action)
    end

    # Keeps the keys of *action* from triggering it, and leaves it out of `#help`.
    def disable(action : T) : Nil
      @disabled << action
      reset
    end

    def enabled?(action : T) : Bool
      !@disabled.includes?(action)
    end

    # Returns the help of the enabled actions that have one, in the order they were bound.
    def help : Array(Help)
      @bindings.compact_map { |binding| binding.help if enabled?(binding.action) && !binding.help.text.empty? }
    end

    # The binding the typed keys complete; keeps them only while they start a longer sequence.
    private def lookup : Binding(T)?
      started = false
      @bindings.each do |binding|
        next unless enabled?(binding.action)
        binding.sequences.each do |sequence|
          next unless starts?(sequence, @typed)
          if sequence.size == @typed.size
            @typed.clear
            return binding
          end
          started = true
        end
      end
      @typed.clear unless started
      nil
    end

    private def parse(text : String) : Array(String)
      sequence = text.split.map do |name|
        key = Key.parse(name) || raise ArgumentError.new("unknown key #{name.inspect} in #{text.inspect}")
        key.to_s
      end
      raise ArgumentError.new("no keys given") if sequence.empty?
      sequence
    end

    private def check(sequence : Array(String), text : String, added : Array(Array(String))) : Nil
      taken = added.any? { |other| clash?(sequence, other) } ||
              @bindings.any?(&.sequences.any? { |other| clash?(sequence, other) })
      raise ArgumentError.new("keys #{text.inspect} clash with another binding") if taken
    end

    private def clash?(a : Array(String), b : Array(String)) : Bool
      a.size < b.size ? starts?(b, a) : starts?(a, b)
    end

    private def starts?(sequence : Array(String), keys : Array(String)) : Bool
      return false if keys.size > sequence.size
      keys.each_with_index.all? { |key, index| sequence[index] == key }
    end
  end
end

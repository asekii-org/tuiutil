module TUIUtil
  struct Key
    # Modifier names `.parse` takes before a key's base name.
    MODIFIERS = {"ctrl", "alt", "super", "shift"}

    # Names of keys that type no character, as `#to_s` gives them.
    NAMES = (InputParser::CSI_FINALS.values + InputParser::TILDE_CODES.values + InputParser::KITTY_KEYS.values +
             ["space"]).to_set

    # Returns the key *name* stands for, such as `"ctrl+j"`, `"G"`, `"alt+<"` or `"shift+tab"`, or nil when it
    # names no key.
    #
    # The key's `#to_s` is *name* written the way key bindings match it: `"shift+g"` gives `"G"`, and `"ctrl+i"`,
    # `"ctrl+m"` and `"ctrl+["` give `"tab"`, `"enter"` and `"esc"`, the keys terminals report them as.
    def self.parse(name : String) : Key?
      return nil if name.empty?
      cut = name.ends_with?('+') ? name.size - 1 : (name.rindex('+').try(&.+(1)) || 0)
      base = name[cut..]
      mods = cut > 1 ? name[0, cut - 1].split('+') : [] of String
      return nil if cut == 1 && base != "+"
      return nil unless mods.all? { |m| MODIFIERS.includes?(m) }
      ctrl, alt, sup, shift = MODIFIERS.map { |m| mods.includes?(m) }
      if base.size == 1
        c = base[0]
        return char(shift ? c.upcase : c) unless ctrl || alt || sup
        if ctrl && !alt && !sup && !shift && (alias_name = InputParser::CTRL_ALIASES[c]?)
          return new(alias_name)
        end
        return new(c.downcase.to_s, ctrl: ctrl, alt: alt, shift: shift || c.uppercase?, super: sup)
      end
      return nil unless NAMES.includes?(base)
      return char(' ') if base == "space" && mods.empty?
      new(base, ctrl: ctrl, alt: alt, shift: shift, super: sup)
    end
  end

  # Keys to press in place of others, for one run of a command.
  #
  # Each entry reads `KEY=KEYS`: pressing KEY presses the space-separated KEYS instead, in order, and an empty
  # KEYS ignores KEY. The keys pressed in place of others are not looked up again, so `j=k` and `k=j` swap them.
  #
  # ```
  # map = TUIUtil::KeyMap.parse(["ctrl+j=down", "ctrl+s=: w enter", "q="])
  # ```
  class KeyMap
    @keys = {} of String => Array(Key)

    # Returns the map *entries* describe.
    #
    # Raises `TUIUtil::Error` when an entry has no `=` or names no key.
    def self.parse(entries : Enumerable(String)) : self
      map = new
      entries.each { |entry| map.add(entry) }
      map
    end

    # Adds the entry `KEY=KEYS`.
    #
    # Raises `TUIUtil::Error` when *entry* has no `=` or names no key.
    def add(entry : String) : self
      at = entry.index('=', 1) || raise Error.new("expected KEY=KEYS but got #{entry.inspect}")
      from = key(entry[0, at], entry)
      @keys[from.to_s] = entry[at + 1..].split.map { |name| key(name, entry) }
      self
    end

    # Returns the keys to press in place of *key*, or nil when it is pressed as it is.
    def []?(key : Key) : Array(Key)?
      @keys[key.to_s]?
    end

    def empty? : Bool
      @keys.empty?
    end

    # Returns *model*, with this map applied to the keys it gets when the map is not empty.
    def wrap(model : Model) : Model
      empty? ? model : Remapped.new(model, self)
    end

    private def key(name : String, entry : String) : Key
      Key.parse(name) || raise Error.new("unknown key #{name.inspect} in #{entry.inspect}")
    end

    # A model that gets its keys through a `KeyMap`.
    # :nodoc:
    class Remapped < Model
      def initialize(@model : Model, @map : KeyMap)
      end

      def init : Cmd?
        @model.init
      end

      def view : String
        @model.view
      end

      def pointer_shape(x : Int32, y : Int32) : VTUtil::PointerShape
        @model.pointer_shape(x, y)
      end

      def text_cursor : TextCursor?
        @model.text_cursor
      end

      def focused=(value : Bool) : Nil
        @model.focused = value
      end

      def update(msg : Msg) : Cmd?
        return @model.update(msg) unless msg.is_a?(KeyMsg) && (keys = @map[msg.key]?)
        cmds = [] of Cmd?
        keys.each do |key|
          cmd = @model.update(KeyMsg.new(key))
          return cmd if cmd == QUIT || cmd == INTERRUPT
          cmds << cmd
        end
        TUIUtil.batch(cmds)
      end
    end
  end
end

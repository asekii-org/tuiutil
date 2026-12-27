module TUIUtil
  # A key press: a named key or a character, with modifiers.
  #
  # `#to_s` gives the name key bindings match on, as in Bubble Tea:
  # the typed text for plain characters (`"a"`, `"G"`), otherwise the
  # keystroke (`"ctrl+c"`, `"alt+b"`, `"shift+tab"`, `"space"`).
  struct Key
    # Modifier names `.parse` takes before a key's base name.
    MODIFIERS = {"ctrl", "alt", "super", "shift"}

    # Names of keys that type no character, as `#to_s` gives them.
    NAMES = (InputParser::CSI_FINALS.values + InputParser::TILDE_CODES.values + InputParser::KITTY_KEYS.values +
             ["space"]).to_set

    # The key's base name: a lowercase character or a name like `up` or `enter`.
    getter code : String

    # The text the key types; empty for named and modified keys.
    getter text : String

    getter? ctrl : Bool
    getter? alt : Bool
    getter? shift : Bool
    getter? super : Bool

    def initialize(@code : String, @text : String = "", *, @ctrl = false, @alt = false, @shift = false,
                   @super = false)
    end

    # Returns the key for the typed character *c*.
    def self.char(c : Char) : Key
      return new("space", " ") if c == ' '
      lower = c.downcase
      new(lower.to_s, c.to_s, shift: lower != c)
    end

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

    # Returns this key with alt held as well; it then types nothing.
    def with_alt : Key
      Key.new(@code, ctrl: @ctrl, alt: true, shift: @shift, super: @super)
    end

    # Returns the modifiers and base name joined, as in `ctrl+shift+up`.
    def keystroke : String
      String.build do |io|
        io << "ctrl+" if @ctrl
        io << "alt+" if @alt
        io << "super+" if @super
        io << "shift+" if @shift && @text.empty?
        io << @code
      end
    end

    def to_s(io : IO) : Nil
      if !@text.empty? && @text != " "
        io << @text
      else
        io << keystroke
      end
    end

    # Returns whether this key's name is one of *names*.
    def matches?(*names : String) : Bool
      names.includes?(to_s)
    end

    # :ditto:
    def matches?(names : Enumerable(String)) : Bool
      names.includes?(to_s)
    end

    # Returns the typed character when the key types exactly one, else nil.
    def char? : Char?
      return nil if @ctrl || @alt || @super || @text.empty?
      @text.size == 1 ? @text[0] : nil
    end
  end
end

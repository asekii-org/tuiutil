module TUIUtil
  # A key press: a named key or a character, with modifiers.
  #
  # `#to_s` gives the name key bindings match on, as in Bubble Tea:
  # the typed text for plain characters (`"a"`, `"G"`), otherwise the
  # keystroke (`"ctrl+c"`, `"alt+b"`, `"shift+tab"`, `"space"`).
  struct Key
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

  # Turns terminal input bytes into key, mouse, paste, focus, clipboard and drag messages.
  #
  # It reads the legacy encodings of xterm, rxvt and the Linux console, xterm's modifyOtherKeys
  # (`CSI 27 ; mods ; code ~`) and the kitty keyboard protocol (`CSI code ; mods u`).
  class InputParser
    PASTE_START = "\e[200~"
    PASTE_END   = "\e[201~"
    # Begins the terminal's answer to a clipboard request.
    CLIPBOARD_START         = "\e]52;"
    private DRAG_DROP_START = "\e]72;"
    private COLOR_STARTS    = {"\e]10;", "\e]11;"}

    CSI_FINALS = {
      'A' => "up", 'B' => "down", 'C' => "right", 'D' => "left",
      'H' => "home", 'F' => "end", 'E' => "begin",
      'P' => "f1", 'Q' => "f2", 'R' => "f3", 'S' => "f4",
    }

    TILDE_CODES = {
      1 => "home", 2 => "insert", 3 => "delete", 4 => "end", 5 => "pgup", 6 => "pgdown",
      7 => "home", 8 => "end", 11 => "f1", 12 => "f2", 13 => "f3", 14 => "f4", 15 => "f5",
      17 => "f6", 18 => "f7", 19 => "f8", 20 => "f9", 21 => "f10", 23 => "f11", 24 => "f12",
      25 => "f13", 26 => "f14", 28 => "f15", 29 => "f16", 31 => "f17", 32 => "f18", 33 => "f19", 34 => "f20",
    }

    # rxvt's arrows: `CSI a` with shift, `SS3 a` with ctrl.
    RXVT_ARROWS = {'a' => "up", 'b' => "down", 'c' => "right", 'd' => "left"}

    # The Linux console's `CSI [ A` to `CSI [ E`.
    CONSOLE_KEYS = {'A' => "f1", 'B' => "f2", 'C' => "f3", 'D' => "f4", 'E' => "f5"}

    # The application keypad's `SS3` finals and the text each key types.
    KEYPAD_TEXT = {
      'j' => '*', 'k' => '+', 'l' => ',', 'm' => '-', 'n' => '.', 'o' => '/', 'X' => '=',
      'p' => '0', 'q' => '1', 'r' => '2', 's' => '3', 't' => '4', 'u' => '5', 'v' => '6', 'w' => '7',
      'x' => '8', 'y' => '9',
    }

    # Key numbers of the kitty keyboard protocol that stand for no character, and the names they are.
    KITTY_KEYS = begin
      h = {
        9 => "tab", 13 => "enter", 27 => "esc", 127 => "backspace",
        57363 => "menu", 57414 => "enter", 57417 => "left", 57418 => "right", 57419 => "up", 57420 => "down",
        57421 => "pgup", 57422 => "pgdown", 57423 => "home", 57424 => "end", 57425 => "insert",
        57426 => "delete", 57427 => "begin",
      }
      (13..35).each { |n| h[57376 + n - 13] = "f#{n}" }
      h
    end

    # Keypad keys of the kitty keyboard protocol, by number, and the character each types.
    KITTY_KEYPAD = begin
      h = {57409 => '.', 57410 => '/', 57411 => '*', 57412 => '-', 57413 => '+', 57415 => '=', 57416 => ','}
      10.times { |d| h[57399 + d] = ('0'.ord + d).chr }
      h
    end

    # Modifier bits of `CSI … ; mods` once 1 is taken off.
    MOD_SHIFT =  1
    MOD_ALT   =  2
    MOD_CTRL  =  4
    MOD_SUPER =  8
    MOD_HYPER = 16
    MOD_META  = 32

    # Modifiers that make a key a command rather than text.
    COMMAND_MODS = MOD_CTRL | MOD_ALT | MOD_SUPER | MOD_HYPER | MOD_META

    # Keys with ctrl that legacy encoding cannot tell from a named key, and that name; the kitty protocol tells
    # them apart, but bindings were made for the legacy names.
    CTRL_ALIASES = {'[' => "esc", 'i' => "tab", 'm' => "enter"}

    @pending = Bytes.empty
    @paste : IO::Memory? = nil
    # The clipboard, drag or color reply read so far, without its introducer.
    @reply : IO::Memory? = nil

    # Whether the next `ESC[row;colR` answers a cursor query. Otherwise it is F3 with modifiers, which some
    # terminals send in the same form.
    # :nodoc:
    property? expect_cursor : Bool = false

    # Whether the terminal was asked for its clipboard. Otherwise its reply is dropped.
    # :nodoc:
    property? expect_clipboard : Bool = false

    # :nodoc:
    # Set while the terminal may report drags.
    property? expect_drag_drop : Bool = false

    # Whether answers to `Queries` are read. Otherwise they are dropped.
    # :nodoc:
    property? expect_replies : Bool = false

    # Returns whether bytes of an unfinished sequence wait for the rest, outside a paste or
    # clipboard, drag or color reply.
    #
    # A reader that sees this should call `#feed` with *flush* once no more bytes come within a short time.
    def pending? : Bool
      !@pending.empty? && @paste.nil? && @reply.nil?
    end

    # Returns the messages *bytes* complete, keeping an unfinished sequence for the next call.
    #
    # With *flush*, an unfinished sequence is read as typed (a lone ESC is the esc key). The end of a paste is
    # never flushed: a paste lasts until its closing sequence arrives.
    def feed(bytes : Bytes, flush : Bool = true) : Array(Msg)
      buf = @pending.empty? ? bytes : (@pending + bytes)
      @pending = Bytes.empty
      msgs = [] of Msg
      i = 0
      while i < buf.size
        if paste = @paste
          i = take_paste(buf, i, paste, msgs)
          next
        end
        if reply = @reply
          i = take_reply(buf, i, reply, msgs)
          next
        end
        consumed = parse_one(buf, i, msgs, flush)
        if consumed == 0
          @pending = buf[i..].dup
          break
        end
        i += consumed
      end
      msgs
    end

    # Adds the pasted bytes from *i* on to *paste* and returns where parsing goes on. The bytes at the end that
    # may begin the closing sequence wait for the next read.
    private def take_paste(buf : Bytes, i : Int32, paste : IO::Memory, msgs : Array(Msg)) : Int32
      ending = PASTE_END.to_slice
      if at = InputParser.index(buf, ending, i)
        paste.write(buf[i, at - i])
        msgs << PasteMsg.new(String.new(paste.to_slice))
        @paste = nil
        return at + ending.size
      end
      held = InputParser.partial_suffix(buf, i, ending)
      paste.write(buf[i, buf.size - i - held])
      @pending = buf[(buf.size - held)..].dup if held > 0
      buf.size
    end

    # Adds the bytes of a clipboard, drag or color reply from *i* on to *reply* and returns where parsing goes on.
    private def take_reply(buf : Bytes, i : Int32, reply : IO::Memory, msgs : Array(Msg)) : Int32
      j = i
      while j < buf.size && buf[j] != 0x07 && buf[j] != 0x1b
        j += 1
      end
      reply.write(buf[i, j - i])
      return j if j == buf.size
      if buf[j] == 0x1b
        if j + 1 == buf.size
          @pending = buf[j..].dup
          return buf.size
        end
        # Another sequence cuts the reply off.
        unless buf[j + 1] == '\\'.ord
          @reply = nil
          return j
        end
        j += 1
      end
      @reply = nil
      body = String.new(reply.to_slice)
      case body
      when .starts_with?("72;")    then msgs << DragDrop::Report.new(body)
      when .starts_with?(/1[01];/) then msgs << Queries::Reply.new(body)
      else
        @expect_clipboard = false
        Clipboard.parse(body).try { |text| msgs << ClipboardMsg.new(text) }
      end
      j + 1
    end

    private def starts?(buf : Bytes, i : Int32, introducer : String) : Bool
      buf.size - i >= introducer.bytesize && buf[i, introducer.bytesize] == introducer.to_slice
    end

    # Returns the index of *needle* in *buf* at or after *from*, or nil.
    # :nodoc:
    def self.index(buf : Bytes, needle : Bytes, from : Int32) : Int32?
      last = buf.size - needle.size
      i = from
      while i <= last
        return i if buf[i] == needle[0] && buf[i, needle.size] == needle
        i += 1
      end
      nil
    end

    # Returns how many bytes at the end of *buf*, after *from*, begin *needle*.
    # :nodoc:
    def self.partial_suffix(buf : Bytes, from : Int32, needle : Bytes) : Int32
      longest = Math.min(needle.size - 1, buf.size - from)
      longest.downto(1) do |n|
        return n if buf[buf.size - n, n] == needle[0, n]
      end
      0
    end

    # Returns the bytes one event at *i* takes (0 when incomplete), appending its message to *msgs*.
    private def parse_one(buf : Bytes, i : Int32, msgs : Array(Msg), flush : Bool) : Int32
      b = buf[i]
      if b == 0x1b
        return parse_escape(buf, i, msgs, flush)
      end
      if b < 0x20 || b == 0x7f
        msgs << KeyMsg.new(control_key(b))
        return 1
      end
      len = utf8_length(b)
      if i + len > buf.size
        return 0 unless flush
        len = buf.size - i
      end
      String.new(buf[i, len]).each_char do |c|
        msgs << KeyMsg.new(Key.char(c))
      end
      len
    end

    private def utf8_length(b : UInt8) : Int32
      case b
      when 0xc0..0xdf then 2
      when 0xe0..0xef then 3
      when 0xf0..0xf7 then 4
      else                 1
      end
    end

    private def control_key(b : UInt8, alt : Bool = false) : Key
      case b
      when 0x00 then Key.new("space", ctrl: true, alt: alt)
      when 0x09 then Key.new("tab", alt: alt)
      when 0x0d then Key.new("enter", alt: alt)
      when 0x1b then Key.new("esc", alt: alt)
      when 0x7f then Key.new("backspace", alt: alt)
      when 0x01..0x1a
        Key.new((b + 0x60).chr.to_s, ctrl: true, alt: alt)
      else
        Key.new(((b & 0x1f) + 0x40).chr.to_s, ctrl: true, alt: alt)
      end
    end

    private def parse_escape(buf : Bytes, i : Int32, msgs : Array(Msg), flush : Bool) : Int32
      if i + 1 >= buf.size
        return 0 unless flush
        msgs << KeyMsg.new(Key.new("esc"))
        return 1
      end
      nxt = buf[i + 1]
      case nxt
      when '['.ord
        parse_csi(buf, i, msgs, flush)
      when 'O'.ord
        parse_ss3(buf, i, msgs, flush)
      when 0x1b
        # rxvt and others send alt with a named key as ESC before the key's own sequence.
        if i + 2 < buf.size && buf[i + 2].in?('['.ord, 'O'.ord)
          inner = [] of Msg
          consumed = parse_escape(buf, i + 1, inner, flush)
          return 0 if consumed == 0
          if (only = inner.first?) && inner.size == 1 && only.is_a?(KeyMsg)
            msgs << KeyMsg.new(only.key.with_alt)
          else
            # An esc typed just before a mouse report, a paste or a sequence without a name.
            msgs << KeyMsg.new(Key.new("esc"))
            msgs.concat(inner)
          end
          return 1 + consumed
        end
        msgs << KeyMsg.new(Key.new("esc"))
        1
      else
        if (@expect_clipboard && starts?(buf, i, CLIPBOARD_START)) ||
           (@expect_drag_drop && starts?(buf, i, DRAG_DROP_START)) ||
           (@expect_replies && COLOR_STARTS.any? { |start| starts?(buf, i, start) })
          @reply = IO::Memory.new
          return 2
        end
        if nxt.in?(']'.ord, 'P'.ord, '_'.ord)
          # A terminal's reply (OSC, DCS, APC) that no one asked for: nothing typed it.
          if ending = string_end(buf, i + 2)
            return ending - i
          end
          return 0 unless flush
        end
        if nxt < 0x20 || nxt == 0x7f
          msgs << KeyMsg.new(control_key(nxt, alt: true))
          return 2
        end
        len = utf8_length(nxt)
        return 0 if i + 1 + len > buf.size && !flush
        len = Math.min(len, buf.size - i - 1)
        c = String.new(buf[i + 1, len])[0]
        code = c == ' ' ? "space" : c.downcase.to_s
        msgs << KeyMsg.new(Key.new(code, alt: true, shift: c.uppercase?))
        1 + len
      end
    end

    # Returns the index after the BEL or ST that ends a control string starting at *from*, or nil when *buf* holds
    # none.
    private def string_end(buf : Bytes, from : Int32) : Int32?
      j = from
      while j < buf.size
        case buf[j]
        when 0x07 then return j + 1
        when 0x1b then return buf[j + 1]? == '\\'.ord ? j + 2 : nil
        end
        j += 1
      end
      nil
    end

    # Reads `SS3` keys: `ESC O` and a final, with an optional modifier number before it.
    private def parse_ss3(buf : Bytes, i : Int32, msgs : Array(Msg), flush : Bool) : Int32
      j = i + 2
      while j < buf.size && buf[j].in?('0'.ord..'9'.ord)
        j += 1
      end
      if j >= buf.size
        return 0 unless flush
        msgs << KeyMsg.new(Key.new("o", alt: true, shift: true))
        return 2
      end
      final = buf[j].chr
      mods = String.new(buf[(i + 2)...j]).to_i?.try { |m| m - 1 } || 0
      if name = CSI_FINALS[final]?
        msgs << KeyMsg.new(InputParser.key(name, mods))
      elsif name = RXVT_ARROWS[final]?
        msgs << KeyMsg.new(Key.new(name, ctrl: true))
      elsif final == 'M'
        msgs << KeyMsg.new(InputParser.key("enter", mods))
      elsif text = KEYPAD_TEXT[final]?
        msgs << KeyMsg.new(Key.char(text))
      end
      j - i + 1
    end

    # Decodes an SGR mouse report, `ESC [ < code ; x ; y M` (`m` on release), or returns nil for one that makes no
    # sense. `MouseMsg::Button::None` moves are only sent to programs that track the hovering pointer.
    private def mouse(params : String, release : Bool) : MouseMsg?
      code, x, y = params[1..].split(';').map(&.to_i?)
      return nil unless code && x && y
      motion = code & 32 != 0
      return nil if motion && code & 64 != 0
      button = if code & 64 != 0
                 {MouseMsg::Button::WheelUp, MouseMsg::Button::WheelDown,
                  MouseMsg::Button::WheelLeft, MouseMsg::Button::WheelRight}[code & 3]
               else
                 {MouseMsg::Button::Left, MouseMsg::Button::Middle, MouseMsg::Button::Right, MouseMsg::Button::None}[code & 3]
               end
      MouseMsg.new(button, x - 1, y - 1, release: release, shift: code & 4 != 0, alt: code & 8 != 0, ctrl: code & 16 != 0,
        motion: motion)
    rescue IndexError
      nil
    end

    private def parse_csi(buf : Bytes, i : Int32, msgs : Array(Msg), flush : Bool) : Int32
      j = i + 2
      if j < buf.size && buf[j] == '['.ord
        return parse_console(buf, i, msgs, flush)
      end
      while j < buf.size && buf[j].in?(0x30..0x3f)
        j += 1
      end
      # rxvt ends modified keys with `$`, which elsewhere starts the intermediate bytes.
      rxvt = j < buf.size && j > i + 2 && buf[j] == '$'.ord && buf[(i + 2)...j].all?(&.in?('0'.ord..'9'.ord))
      unless rxvt
        while j < buf.size && buf[j].in?(0x20..0x2f)
          j += 1
        end
      end
      if j >= buf.size
        return 0 unless flush
        # Alt with `[`, as typed: what follows is typed text.
        msgs << KeyMsg.new(Key.new("[", alt: true))
        return 2
      end
      final = buf[j].chr
      params = String.new(buf[(i + 2)...j])
      len = j - i + 1

      if final == '~' && params == "200"
        @paste = IO::Memory.new
        return len
      end
      if params.starts_with?('<') && final.in?('M', 'm')
        mouse(params, final == 'm').try { |m| msgs << m }
        return len
      end
      if @expect_replies && params.starts_with?('?') && final.in?('c', 'n', 'y')
        msgs << Queries::Reply.new(params + final)
        return len
      end
      return len if params.starts_with?('<') || params.starts_with?('?') || params.starts_with?('>') ||
                    params.starts_with?('=')

      if final == 'R' && @expect_cursor && (row = params.partition(';')[0].to_i?)
        @expect_cursor = false
        msgs << CursorMsg.new(row - 1)
        return len
      end

      if params.empty? && final.in?('I', 'O')
        msgs << FocusMsg.new(final == 'I')
        return len
      end

      parts = params.split(';')
      if final == 'u'
        kitty(parts).try { |key| msgs << KeyMsg.new(key) }
        return len
      end
      if final == '~' && parts[0] == "27" && parts.size >= 3
        # xterm's modifyOtherKeys: `CSI 27 ; mods ; code ~`.
        mods = (parts[1].to_i? || 1) - 1
        parts[2].to_i?.try { |code| InputParser.code_key(code, mods) }.try { |key| msgs << KeyMsg.new(key) }
        return len
      end

      mods = (parts[1]?.try(&.split(':').first.to_i?) || 1) - 1
      name = case final
             when '~', '$', '^', '@'
               mods |= MOD_SHIFT if final.in?('$', '@')
               mods |= MOD_CTRL if final.in?('^', '@')
               TILDE_CODES[parts[0].to_i? || 0]?
             when 'Z'
               mods |= MOD_SHIFT
               "tab"
             else
               if params.empty? && (arrow = RXVT_ARROWS[final]?)
                 mods |= MOD_SHIFT
                 arrow
               else
                 CSI_FINALS[final]?
               end
             end
      msgs << KeyMsg.new(InputParser.key(name, mods)) if name
      len
    end

    # Reads the Linux console's function keys, `ESC [ [ A` to `ESC [ [ E`.
    private def parse_console(buf : Bytes, i : Int32, msgs : Array(Msg), flush : Bool) : Int32
      if i + 3 >= buf.size
        return 0 unless flush
        msgs << KeyMsg.new(Key.new("[", alt: true))
        return 2
      end
      if name = CONSOLE_KEYS[buf[i + 3].chr]?
        msgs << KeyMsg.new(Key.new(name))
      end
      4
    end

    # Returns the key of a kitty keyboard protocol report, `CSI code[:shifted[:base]] ; mods[:event] ; text u`,
    # or nil for releases and keys without a name.
    private def kitty(parts : Array(String)) : Key?
      codes = parts[0].split(':')
      code = codes[0].to_i? || return nil
      shifted = codes[1]?.try(&.to_i?) || 0
      fields = parts[1]?.try(&.split(':'))
      mods = (fields.try(&.[0]?).try(&.to_i?) || 1) - 1
      return nil if fields.try(&.[1]?) == "3"
      # On another layout, a command key goes by the key of the US layout in its place, so ctrl+c stays ctrl+c.
      if mods & COMMAND_MODS != 0 && code >= 0x80 && (base = codes[2]?.try(&.to_i?)) && 0x20 < base < 0x7f
        code = base
        shifted = 0
      end
      InputParser.code_key(code, mods, shifted)
    end

    # Returns the key for the named key *name* with the modifier bits *mods*.
    # :nodoc:
    def self.key(name : String, mods : Int32) : Key
      Key.new(name, ctrl: mods & MOD_CTRL != 0, alt: mods & (MOD_ALT | MOD_META) != 0,
        shift: mods & MOD_SHIFT != 0, super: mods & (MOD_SUPER | MOD_HYPER) != 0)
    end

    # Returns the key for the character or key number *code* with the modifier bits *mods*, or nil for keys
    # without a name, as modifier keys and media keys. *shifted* is the character shift makes, when known.
    #
    # Keys are named as their legacy encoding names them: shift with a letter stays (`alt+shift+a`), shift with
    # another character gives the shifted one (`alt+<`), and shift alone with text keys types the text.
    # :nodoc:
    def self.code_key(code : Int32, mods : Int32, shifted : Int32 = 0) : Key?
      if name = (code == 8 ? "backspace" : KITTY_KEYS[code]?)
        # Terminals send backspace with shift as plain backspace in their legacy encoding.
        mods &= ~MOD_SHIFT if name == "backspace"
        return key(name, mods)
      end
      command = mods & COMMAND_MODS != 0
      if c = KITTY_KEYPAD[code]?
        return command ? key(c.to_s, mods) : Key.char(c)
      end
      return nil unless text_code?(code)
      char = code.chr
      if mods & MOD_SHIFT != 0
        char = text_code?(shifted) ? shifted.chr : char.upcase
      end
      return Key.char(char) unless command
      return key("space", mods) if char == ' '
      if mods & (COMMAND_MODS | MOD_SHIFT) == MOD_CTRL && (alias_name = CTRL_ALIASES[char]?)
        return key(alias_name, mods & ~MOD_CTRL)
      end
      if char.letter?
        mods |= MOD_SHIFT if char.uppercase?
        return key(char.downcase.to_s, mods)
      end
      key(char.to_s, mods & ~MOD_SHIFT)
    end

    # Returns whether *code* is a character that can be typed: no control character, surrogate or private use.
    private def self.text_code?(code : Int32) : Bool
      0x20 <= code <= 0x10ffff && code != 0x7f && !(0xd800..0xdfff).includes?(code) && !(0xe000..0xf8ff).includes?(code)
    end
  end
end

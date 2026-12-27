require "unicodeutil"

module TUIUtil
  # Splits terminal text into escape sequences, C0 controls and grapheme clusters.
  module Ansi
    ESC = 0x1b_u8
    BEL = 0x07_u8

    RESET = "\e[m"

    # The kind of a token `.each_token` yields.
    enum Token : UInt8
      Text
      Control
      Escape
    end

    TEXT_POLICY = UnicodeUtil::Cells::Policy.new(escapes: false)

    # Yields every token of *s*: its kind, byte offset, byte size and display width.
    #
    # Escape sequences follow the DEC parser rules: CSI ends at its final byte,
    # OSC, DCS, SOS, PM and APC end at BEL or ST, and an unterminated sequence
    # takes the rest of the text.
    def self.each_token(s : String, & : Token, Int32, Int32, Int32 ->) : Nil
      bytes = s.to_slice
      i = 0
      n = bytes.size
      while i < n
        b = bytes[i]
        if b == ESC
          len = escape_length(bytes, i)
          yield Token::Escape, i, len, 0
          i += len
        elsif b < 0x20 || b == 0x7f
          yield Token::Control, i, 1, 0
          i += 1
        else
          j = i + 1
          while j < n
            c = bytes[j]
            break if c == ESC || c < 0x20 || c == 0x7f
            j += 1
          end
          start = i
          UnicodeUtil::Cells.each_cluster(bytes[start, j - start], TEXT_POLICY) do |offset, size, width|
            yield Token::Text, start + offset, size, width
          end
          i = j
        end
      end
    end

    # Returns the byte length of the escape sequence starting at *i* (an ESC byte).
    def self.escape_length(bytes : Bytes, i : Int32) : Int32
      n = bytes.size
      j = i + 1
      return 1 if j >= n
      case bytes[j]
      when '['.ord
        j += 1
        while j < n
          c = bytes[j]
          return j - i + 1 if 0x40 <= c <= 0x7e
          return j - i if c == ESC
          j += 1
        end
        n - i
      when ']'.ord, 'P'.ord, 'X'.ord, '^'.ord, '_'.ord
        j += 1
        while j < n
          c = bytes[j]
          return j - i + 1 if c == BEL
          if c == ESC
            return j - i + 2 if j + 1 < n && bytes[j + 1] == '\\'.ord
            return j - i
          end
          j += 1
        end
        n - i
      else
        while j < n && 0x20 <= bytes[j] <= 0x2f
          j += 1
        end
        j < n ? j - i + 1 : n - i
      end
    end

    # Returns *s* without escape sequences; C0 controls stay.
    def self.strip(s : String) : String
      return s unless s.includes?('\e')
      String.build(s.bytesize) do |io|
        each_token(s) do |kind, offset, size, _|
          io.write(s.to_slice[offset, size]) unless kind.escape?
        end
      end
    end

    # Returns the display width of *s*, ignoring escape sequences and controls.
    def self.width(s : String) : Int32
      w = 0
      each_token(s) { |kind, _, _, width| w += width if kind.text? }
      w
    end

    # Returns *line* with each tab as the spaces up to the next multiple of *size* columns.
    def self.expand_tabs(line : String, size : Int32 = 8) : String
      return line unless line.includes?('\t')
      col = 0
      String.build(line.bytesize + size) do |io|
        each_token(line) do |kind, offset, bytes, width|
          if bytes == 1 && line.byte_at(offset) == 0x09
            pad = size - col % size
            pad.times { io << ' ' }
            col += pad
          else
            io.write(line.to_slice[offset, bytes])
            col += width if kind.text?
          end
        end
      end
    end

    # Returns the widest line of *s*.
    def self.max_line_width(s : String) : Int32
      s.split('\n').max_of { |line| width(line) }
    end
  end
end

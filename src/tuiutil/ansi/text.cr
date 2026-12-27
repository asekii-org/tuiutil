module TUIUtil::Ansi
  # Returns *s* wrapped to *limit* cells, breaking at spaces and *breakpoints*,
  # and inside words longer than *limit*; escape sequences take no cells.
  def self.wrap(s : String, limit : Int32, breakpoints : String = "") : String
    return s if limit < 1
    Wrapper.new(limit, breakpoints).run(s)
  end

  private class Wrapper
    @buf = IO::Memory.new
    @word = IO::Memory.new
    @space = IO::Memory.new
    @space_width = 0
    @cur_width = 0
    @word_len = 0

    def initialize(@limit : Int32, @breakpoints : String)
    end

    def run(s : String) : String
      bytes = s.to_slice
      Ansi.each_token(s) do |kind, offset, size, width|
        chunk = bytes[offset, size]
        case kind
        in .escape?
          @word.write(chunk)
        in .control?
          control(chunk[0].unsafe_chr, chunk)
        in .text?
          if size == 1
            ascii(chunk[0].unsafe_chr, chunk)
          else
            cluster(String.new(chunk), chunk, width)
          end
        end
      end
      flush
      @buf.to_s
    end

    private def add_space
      return if @space_width == 0 && @space.empty?
      @cur_width += @space_width
      @buf.write(@space.to_slice)
      @space.clear
      @space_width = 0
    end

    private def add_word
      return if @word.empty?
      add_space
      @cur_width += @word_len
      @buf.write(@word.to_slice)
      @word.clear
      @word_len = 0
    end

    # Writes the pending word, or without one the pending spaces if they fit the line.
    private def flush
      if @word_len == 0
        if @cur_width + @space_width > @limit
          @cur_width = 0
        else
          @buf.write(@space.to_slice)
        end
        @space.clear
        @space_width = 0
      end
      add_word
    end

    private def add_newline
      @buf << '\n'
      @cur_width = 0
      @space.clear
      @space_width = 0
    end

    private def control(c : Char, chunk : Bytes)
      if c == '\n'
        flush
        add_newline
      else
        ascii(c, chunk)
      end
    end

    private def ascii(c : Char, chunk : Bytes)
      if c.ascii_whitespace?
        add_word
        @space.write(chunk)
        @space_width += 1
      elsif c == '-' || @breakpoints.includes?(c)
        add_space
        if @cur_width + @word_len >= @limit
          @word.write(chunk)
          @word_len += 1
        else
          add_word
          @buf.write(chunk)
          @cur_width += 1
        end
      else
        add_newline if @cur_width == @limit
        @word.write(chunk)
        @word_len += 1
        add_word if @word_len == @limit
        add_newline if @cur_width + @word_len + @space_width > @limit
      end
    end

    private def cluster(text : String, chunk : Bytes, width : Int32)
      r = text[0]
      if r.whitespace? && r != '\u00A0'
        add_word
        @space.write(chunk)
        @space_width += width
      elsif !@breakpoints.empty? && text.each_char.any? { |ch| @breakpoints.includes?(ch) }
        add_space
        if @cur_width + @word_len + width > @limit
          @word.write(chunk)
          @word_len += width
        else
          add_word
          @buf.write(chunk)
          @cur_width += width
        end
      else
        add_word if @word_len + width > @limit
        @word.write(chunk)
        @word_len += width
        add_newline if @cur_width + @word_len + @space_width > @limit
        add_word if @word_len == @limit
      end
    end
  end

  # Returns *s* cut to *length* cells with *tail* appended when cut; escape sequences are kept.
  def self.truncate(s : String, length : Int32, tail : String = "") : String
    return s if width(s) <= length
    length -= width(tail)
    return "" if length < 0
    bytes = s.to_slice
    cur = 0
    ignoring = false
    String.build(s.bytesize) do |io|
      each_token(s) do |kind, offset, size, w|
        chunk = bytes[offset, size]
        case kind
        in .text?
          cur += w
          if cur > length
            unless ignoring
              ignoring = true
              io << tail
            end
            next
          end
          io.write(chunk) unless ignoring
        in .control?
          io.write(chunk) unless ignoring
        in .escape?
          io.write(chunk)
        end
      end
    end
  end

  # Returns *s* with its first *n* cells removed and *prefix* put in their place.
  def self.truncate_left(s : String, n : Int32, prefix : String = "") : String
    return s if n <= 0
    bytes = s.to_slice
    cur = 0
    ignoring = true
    String.build(s.bytesize) do |io|
      each_token(s) do |kind, offset, size, w|
        chunk = bytes[offset, size]
        if !ignoring
          io.write(chunk)
          next
        end
        case kind
        in .text?
          cur += w
          if cur > n
            ignoring = false
            io << prefix
            io.write(chunk)
          end
        in .control?
          # dropped while cutting
        in .escape?
          io.write(chunk)
        end
      end
    end
  end

  # Returns the cells of *s* from column *left* up to *right*.
  def self.cut(s : String, left : Int32, right : Int32) : String
    return "" if right <= left
    return truncate(s, right) if left == 0
    truncate_left(truncate(s, right), left)
  end

  # Returns *s* broken into lines of at most *limit* cells, cutting anywhere.
  def self.hardwrap(s : String, limit : Int32, preserve_space : Bool = true) : String
    return s if limit < 1
    bytes = s.to_slice
    cur = 0
    forceful = false
    String.build(s.bytesize) do |io|
      each_token(s) do |kind, offset, size, w|
        chunk = bytes[offset, size]
        case kind
        in .text?
          if cur + w > limit
            io << '\n'
            cur = 0
            forceful = true
          end
          if cur == 0 && !preserve_space && forceful && size == 1 && chunk[0].unsafe_chr.ascii_whitespace?
            next
          end
          forceful = false if cur > 0
          io.write(chunk)
          cur += w
        in .control?
          if chunk[0] == '\n'.ord
            cur = 0
            forceful = false
          end
          io.write(chunk)
        in .escape?
          io.write(chunk)
        end
      end
    end
  end
end

module TUIUtil
  # Draws frames inline below the cursor or on the alternate screen, repainting the lines that changed in place.
  class Renderer
    HIDE_CURSOR = "\e[?25l"
    SHOW_CURSOR = "\e[?25h"
    PASTE_ON    = "\e[?2004h"
    PASTE_OFF   = "\e[?2004l"
    ALT_SCREEN  = "\e[?1049h"
    MAIN_SCREEN = "\e[?1049l"
    CLEAR_LINE  = "\e[2K"
    CLEAR_BELOW = "\e[J"
    CURSOR_HOME = "\e[H"
    CURSOR_ASK  = "\e[6n"
    # Synchronized output: the terminal shows what comes between the two at once.
    SYNC_ON  = "\e[?2026h"
    SYNC_OFF = "\e[?2026l"
    # The kitty keyboard protocol, with keys that tell esc, alt and ctrl apart and with the shifted character.
    KITTY_ON  = "\e[>5u"
    KITTY_OFF = "\e[<u"
    # The same with releases, modifier keys and the text of every key.
    KITTY_EVENTS_ON = "\e[>31u"
    # xterm's modifyOtherKeys, for terminals without the kitty protocol.
    MODIFY_ON  = "\e[>4;1m"
    MODIFY_OFF = "\e[>4m"

    @lines = [] of String
    @last_frame : String? = nil
    # The width the previous frame was drawn at, 0 when unknown.
    @cols = 0
    # The height of the screen the previous frame was drawn on, 0 when unknown.
    @rows = 0
    # Whether no line of the last frame leaves a style, link or cursor move to the lines after it.
    @closed = false
    # Lines the last frame lost at the top because the screen was too short.
    @dropped = 0
    # The screen row of the frame's first line, nil when unknown.
    @top : Int32? = nil
    # How far the cursor was below the frame's first line when its position was asked for.
    @asked : Int32? = nil
    # Text to print on the main screen once the alternate one is left.
    @above = [] of String
    @syncing = false
    # The text cursor last asked for, shown or not.
    @cursor : TextCursor? = nil
    # The index in `@lines` and the column of the shown text cursor, nil while the cursor is hidden on the last line.
    @spot : {Int32, Int32}? = nil
    # The shape and colour the terminal's cursor has now.
    @cursor_shape = TextCursor::Shape::Default
    @cursor_color : Color? = nil
    # Whether the better key reports are on. Turning them off twice would take the flags of the shell.
    @keys_live = false

    getter? alt_screen : Bool
    # The most rows an inline frame takes; it loses lines at the top beyond that.
    getter max_height : Int32?

    def initialize(@io : IO::FileDescriptor, *, @alt_screen : Bool = false, @max_height : Int32? = nil,
                   key_events : Bool = false, term : String? = ENV["TERM"]?)
      @profile = Ansi::Profile.detect(@io, ENV.to_h)
      @keys_on, @keys_off = Renderer.keyboard(term, key_events)
      @sync = !@keys_on.empty?
    end

    # Returns the sequences that turn the better key reports on and off for the terminal named *term*.
    #
    # Terminals that do not know them ignore the kitty ones. modifyOtherKeys goes only to terminals that take
    # xterm's sequences, since others read it as underlined bold. *events* asks for releases and modifier keys too.
    # :nodoc:
    def self.keyboard(term : String?, events : Bool = false) : {String, String}
      return {"", ""} if term.nil? || term.in?("dumb", "linux") || term.starts_with?("vt")
      kitty_on = events ? KITTY_EVENTS_ON : KITTY_ON
      if term.starts_with?("xterm") || term.starts_with?("tmux") || term.starts_with?("screen") ||
         term.starts_with?("foot")
        {kitty_on + MODIFY_ON, MODIFY_OFF + KITTY_OFF}
      else
        {kitty_on, KITTY_OFF}
      end
    end

    # Hides the cursor and turns on bracketed paste, the better key reports (and the alternate screen when asked).
    def start : Nil
      @io << ALT_SCREEN << CURSOR_HOME if @alt_screen
      @io << HIDE_CURSOR << PASTE_ON
      keys_on
      @io.flush
    end

    # Returns whether the terminal may know the better key reports.
    # :nodoc:
    def keys? : Bool
      !@keys_on.empty?
    end

    private def keys_on : Nil
      @io << @keys_on
      @keys_live = true
    end

    # Turns the better key reports off and returns whether they were on.
    # :nodoc:
    def keys_off : Bool
      return false unless @keys_live
      @io << @keys_off
      @keys_live = false
      true
    end

    # Draws *view*, replacing the previous frame, and shows *cursor* on it. Lines that stay the same are not written
    # again. A cursor outside the lines shown stays hidden.
    def render(view : String, cursor : TextCursor? = nil) : Nil
      cols, rows = Term.size(@io) || {0, 0}
      if view == @last_frame && cols == @cols && rows == @rows
        return if cursor == @cursor
        synchronize do
          @io << String.build do |io|
            park(io, cols)
            place(io, cursor)
          end
        end
        return
      end
      known = !@last_frame.nil?
      @last_frame = view
      lines = @profile.convert(view).split('\n')
      lines = lines.map { |l| Ansi.truncate(l, cols) } if cols > 0
      # Terminals drop blank cells when they reflow, so padding would make rewinding count rows that are gone.
      lines = lines.map { |l| Renderer.trim(l) }
      dropped = 0
      limit = rows
      if !@alt_screen && (max = @max_height)
        limit = rows > 0 ? Math.min(rows, max) : max
      end
      if limit > 0 && lines.size > limit
        # The alternate screen clips the frame at the bottom; inline frames drop lines from the top.
        dropped = lines.size - limit unless @alt_screen
        lines = lines[dropped, limit]
      end
      closed = lines.all? { |l| Renderer.closed?(l) }
      # A line that leaves a style open colours the ones below it, so those cannot be skipped.
      same_place = known && cols > 0 && cols == @cols && rows == @rows && dropped == @dropped &&
                   lines.size == @lines.size
      frame = same_place && closed && @closed ? changes(lines) : repaint(lines, cols, closed)
      return if frame.empty? && cursor == @cursor
      # Parking measures the previous frame, so it comes before the new one is stored.
      parked = String.build { |io| park(io, cols) }
      # A frame of another height may have scrolled the screen.
      forget_position if lines.size != @lines.size || cols != @cols
      @dropped = dropped
      @lines = lines
      @closed = closed
      @cols = cols
      @rows = rows
      synchronize do
        @io << parked << frame << String.build { |io| place(io, cursor) }
      end
    end

    # Prints *text* above the inline frame, where it scrolls away with the terminal's history, and draws the frame
    # again. On the alternate screen the text waits until the main screen is back.
    def print_above(text : String) : Nil
      if @alt_screen
        @above << text
        return
      end
      frame = @last_frame
      cursor = @cursor
      synchronize do
        @io << String.build { |io| write_above(io, text) }
        @lines = [] of String
        invalidate
        render(frame, cursor) if frame
      end
    end

    # Moves the frame to the alternate screen or back; the next `#render` draws it there.
    def alt_screen=(on : Bool) : Bool
      return on if on == @alt_screen
      # kitty keeps the key flags of each screen apart.
      keys_off
      if on
        @io << String.build { |io| clear(io) } << ALT_SCREEN << CURSOR_HOME
      else
        @io << MAIN_SCREEN
      end
      @alt_screen = on
      keys_on
      @io << HIDE_CURSOR
      @lines = [] of String
      @dropped = 0
      @spot = nil
      invalidate
      flush_above unless on
      @io.flush
      on
    end

    # Makes the next `#render` draw every line, as after something else wrote to the screen.
    def invalidate : Nil
      @last_frame = nil
      forget_position
    end

    # Draws the last frame *view*, restores the cursor and leaves the cursor below the output.
    def stop(view : String) : Nil
      # kitty keeps the key flags of each screen apart, so they go off on the screen they went on.
      keys_off
      if @alt_screen
        @io << MAIN_SCREEN
        flush_above
      else
        if view.empty?
          @io << String.build { |io| clear(io) }
        else
          render(view)
          @io << "\r\n"
        end
      end
      @io << String.build { |io| restyle(io, TextCursor::Shape::Default, nil) }
      @io << PASTE_OFF << SHOW_CURSOR
      @io.flush
      @cursor = nil
      @spot = nil
      @lines.clear
      invalidate
    end

    # Returns the line of the last view shown at screen row *y*, or nil while the frame's position is unknown. Rows
    # above and below the frame give lines outside the view.
    # :nodoc:
    def view_row(y : Int32) : Int32?
      return y if @alt_screen
      @top.try { |top| y - top + @dropped }
    end

    # Asks the terminal for the cursor's position; the answer goes to `#cursor_at`.
    # :nodoc:
    def ask_position : Nil
      cols = Term.size(@io).try(&.[0]) || 0
      @asked = Renderer.rows(@lines, @cols, cols) - 1 - rows_below(cols)
      @io << CURSOR_ASK
      @io.flush
    end

    # Takes the screen row the cursor was on when `#ask_position` was called. It is ignored when the frame has
    # changed height since.
    # :nodoc:
    def cursor_at(row : Int32) : Nil
      @asked.try { |below| @top = row - below }
      @asked = nil
    end

    # Drops the frame's position, as after a resize.
    # :nodoc:
    def forget_position : Nil
      @top = nil
      @asked = nil
    end

    # Writes what the block writes as one update of the screen.
    private def synchronize(&) : Nil
      outer = @syncing
      @syncing = true
      @io << SYNC_ON if @sync && !outer
      yield
    ensure
      unless outer
        @syncing = false
        @io << SYNC_OFF if @sync
        @io.flush
      end
    end

    # Clears the previous frame and leaves the cursor where it began.
    private def clear(io : IO) : Nil
      cols = Term.size(@io).try(&.[0]) || 0
      park(io, cols)
      rewind(io, cols)
      io << CLEAR_LINE << CLEAR_BELOW
    end

    private def write_above(io : IO, text : String) : Nil
      clear(io)
      write_lines(io, text)
    end

    private def flush_above : Nil
      @above.each { |text| write_lines(@io, text) }
      @above.clear
    end

    private def write_lines(io : IO, text : String) : Nil
      @profile.convert(text).split('\n') { |line| io << line << "\e[m\r\n" }
    end

    # Returns the output that draws all of *lines* over the previous frame. Unless they are *closed*, it ends any
    # style and link they leave open, which would otherwise colour the next frame.
    private def repaint(lines : Array(String), cols : Int32, closed : Bool) : String
      String.build do |io|
        rewind(io, cols)
        lines.each_with_index do |line, i|
          io << "\r\n" if i > 0
          io << CLEAR_LINE << line
        end
        io << "\e[m\e]8;;\e\\" unless closed
        io << CLEAR_BELOW if lines.size < Renderer.rows(@lines, @cols, cols)
      end
    end

    # Returns the output that draws only the lines that differ from the previous frame, which has as many lines.
    # The cursor starts and ends on the last line.
    private def changes(lines : Array(String)) : String
      last = lines.size - 1
      String.build do |io|
        at = last
        lines.each_with_index do |line, i|
          next if line == @lines[i]
          move(io, at, i)
          io << '\r' << CLEAR_LINE << line
          at = i
        end
        move(io, at, last)
      end
    end

    # Hides a shown text cursor and moves it back to the last line, where drawing starts, now that the terminal is
    # *cols* wide.
    private def park(io : IO, cols : Int32) : Nil
      return unless @spot
      io << HIDE_CURSOR
      move(io, 0, rows_below(cols))
      @spot = nil
    end

    # Shows *cursor* on the frame just drawn, from the last line.
    private def place(io : IO, cursor : TextCursor?) : Nil
      @cursor = cursor
      return unless cursor
      line = cursor.y - @dropped
      return unless cursor.x >= 0 && 0 <= line < @lines.size
      column = @cols > 0 ? Math.min(cursor.x, @cols - 1) : cursor.x
      move(io, @lines.size - 1, line)
      io << '\r'
      io << "\e[" << column << 'C' if column > 0
      restyle(io, cursor.shape, cursor.color)
      io << SHOW_CURSOR
      @spot = {line, column}
    end

    # Gives the terminal's cursor *shape* and *color*, nil being the terminal's own colour.
    private def restyle(io : IO, shape : TextCursor::Shape, color : Color?) : Nil
      return unless @sync
      if shape != @cursor_shape
        io << "\e[" << shape.value << " q"
        @cursor_shape = shape
      end
      return if color == @cursor_color || @profile < Ansi::Profile::ANSI
      if color
        io << "\e]12;#"
        color.rgb.each { |part| io << part.to_s(16).rjust(2, '0') }
        io << "\e\\"
      else
        io << "\e]112\e\\"
      end
      @cursor_color = color
    end

    # Returns how many rows the last one of the frame is below the cursor, now that the terminal is *cols* wide.
    private def rows_below(cols : Int32) : Int32
      return 0 unless spot = @spot
      line, column = spot
      rows = Renderer.rows(@lines[line..], @cols, cols) - 1
      return rows unless 0 < cols < @cols
      # The cursor's own line may have wrapped, with the cursor on one of its later rows.
      rows - Math.min(column // cols, Renderer.rows(@lines[line, 1], @cols, cols) - 1)
    end

    # Moves the cursor from line *from* to line *to*.
    private def move(io : IO, from : Int32, to : Int32) : Nil
      if to < from
        io << "\e[" << from - to << 'A'
      elsif to > from
        io << "\e[" << to - from << 'B'
      end
    end

    # Moves the cursor to the start of the previous frame, now that the terminal is *cols* wide.
    private def rewind(io : IO, cols : Int32) : Nil
      io << '\r'
      up = Renderer.rows(@lines, @cols, cols) - 1
      io << "\e[" << up << 'A' if up > 0
    end

    # Returns the rows *lines* drawn *was* columns wide take once the terminal is *now* wide. Terminals that
    # reflow (most do) wrap lines wider than a narrower window onto more rows.
    def self.rows(lines : Array(String), was : Int32, now : Int32) : Int32
      return lines.size unless 0 < now < was
      lines.sum { |line| Math.max(1, (Ansi.width(line) + now - 1) // now) }
    end

    # Returns whether *line* ends in no style and no link, and holds nothing that acts beyond the line.
    # :nodoc:
    def self.closed?(line : String) : Bool
      plain = true
      linked = false
      Ansi.each_token(line) do |kind, offset, size, _|
        case kind
        in .text?
        in .control?
          return false
        in .escape?
          sequence = line.byte_slice(offset, size)
          if sequence.starts_with?("\e[") && sequence.ends_with?('m')
            plain = sequence.in?("\e[m", "\e[0m")
          elsif sequence.starts_with?("\e]8;")
            linked = !sequence.lchop("\e]8;").partition(';')[2].rstrip("\a\e\\").empty?
          else
            return false
          end
        end
      end
      plain && !linked
    end

    # Returns *line* without the spaces at its end that are drawn in no style; clearing the line already blanks
    # them. Spaces in a style, as a coloured background, stay.
    def self.trim(line : String) : String
      return line unless line.ends_with?(' ') || line.ends_with?('m')
      # Byte offset after the last cell that must stay, and whether no style is active.
      keep = 0
      plain = true
      reader = Char::Reader.new(line)
      while reader.has_next?
        char = reader.current_char
        if char == '\e'
          start = reader.pos
          reader.next_char
          if reader.current_char == '['
            reader.next_char
            while reader.has_next? && !reader.current_char.in?('@'..'~')
              reader.next_char
            end
            if reader.current_char == 'm'
              params = line.byte_slice(start + 2, reader.pos - start - 2)
              plain = params.empty? || params == "0"
            end
          end
          reader.next_char if reader.has_next?
          next
        end
        reader.next_char
        keep = reader.pos unless char == ' ' && plain
      end
      return line if keep == line.bytesize
      # Drop the unstyled spaces but keep the escape sequences among and after them.
      String.build do |io|
        io << line.byte_slice(0, keep)
        line.byte_slice(keep).scan(/\e(?:\[[0-?]*[ -\/]*[@-~]|.)/) { |m| io << m[0] }
      end
    end
  end
end

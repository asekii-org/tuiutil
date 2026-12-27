module TUIUtil
  # A bordered table of text cells, sized to its content or to a given width and height.
  #
  # ```
  # table = TUIUtil::Table.new(%w(name qty), [%w(apple 3), %w(pear 10)])
  # table.border = TUIUtil::Border::ROUNDED
  # puts table.render
  # ```
  class Table
    # The row index the style function receives for the header row.
    HEADER_ROW = -1

    property headers : Array(String)
    property rows : Array(Array(String))
    property border : Border = Border::NORMAL
    property border_style : Style = Style.new
    property? border_top : Bool = true
    property? border_bottom : Bool = true
    property? border_left : Bool = true
    property? border_right : Bool = true
    property? border_header : Bool = true
    property? border_column : Bool = true
    property? border_row : Bool = false
    property? wrap : Bool = true
    property width : Int32 = 0
    # Height of the table; rows that do not fit collapse into an overflow row.
    property height : Int32 = 0
    property y_offset : Int32 = 0
    property base_style : Style = Style.new

    # Returns the style of the cell at *row* (`HEADER_ROW` for headers) and *col*.
    property style_func : Proc(Int32, Int32, Style) = ->(_row : Int32, _col : Int32) { Style.new }

    @widths = [] of Int32
    @heights = [] of Int32
    @first_visible = 0
    @last_visible = -2
    @overflow_height = 0

    def initialize(@headers : Array(String) = [] of String, @rows : Array(Array(String)) = [] of Array(String))
    end

    private def columns : Int32
      @rows.max_of?(&.size) || 0
    end

    private def at(row : Int32, col : Int32) : String
      @rows[row]?.try(&.[col]?) || ""
    end

    private def style(row : Int32, col : Int32) : Style
      @style_func.call(row, col).inherit(@base_style)
    end

    # Returns the table drawn with its borders and styles.
    def render : String
      has_headers = !@headers.empty?
      has_rows = !@rows.empty?
      count = columns
      return "" unless has_headers || has_rows
      if has_headers
        (@headers.size...count).each { @headers << "" }
      end

      resize

      body = String.build do |io|
        io << top_border << '\n' if border_top?
        io << header_row if has_headers
        if has_rows
          r = @first_visible
          while r < @rows.size
            break if @last_visible != -2 && r > @last_visible
            io << row(r, count, false)
            r += 1
          end
          io << row(@last_visible + 1, count, true) if @last_visible != -2
        end
        io << bottom_border if border_bottom?
      end
      Style.new
        .max_height(Math.min(@height, computed_height))
        .max_width(@width)
        .render(body.rchop('\n'))
    end

    # :ditto:
    def to_s(io : IO) : Nil
      io << render
    end

    private def computed_height : Int32
      has_headers = !@headers.empty?
      @heights.sum - 1 + (has_headers ? 1 : 0) + (border_top? ? 1 : 0) + (border_bottom? ? 1 : 0) +
        (border_header? ? 1 : 0) + @rows.size * (border_row? ? 1 : 0)
    end

    private def edge(left : String, fill : String, middle : String, right : String) : String
      String.build do |io|
        io << @border_style.render(left) if border_left?
        @widths.each_with_index do |w, i|
          io << @border_style.render(fill * w)
          io << @border_style.render(middle) if i < @widths.size - 1 && border_column?
        end
        io << @border_style.render(right) if border_right?
      end
    end

    private def top_border : String
      edge(@border.top_left, @border.top, @border.middle_top, @border.top_right)
    end

    private def bottom_border : String
      edge(@border.bottom_left, @border.bottom, @border.middle_bottom, @border.bottom_right)
    end

    private def side(char : String, height : Int32) : String
      (@border_style.render(char) + "\n") * height
    end

    private def header_row : String
      height = @heights[0]
      left = side(@border.left, height)
      cells = [] of String
      cells << left if border_left?
      @headers.each_with_index do |header, j|
        cs = style(HEADER_ROW, j)
        header = truncate_cell(header, HEADER_ROW, j)
        cells << cs.height(height - cs.vertical_margins).width(@widths[j] - cs.horizontal_margins).render(header)
        cells << left if j < @headers.size - 1 && border_column?
      end
      cells << side(@border.right, height) if border_right?
      cells.map! { |c| c.rstrip('\n') }
      String.build do |io|
        io << TUIUtil.join_horizontal(Pos::TOP, cells) << '\n'
        io << edge(@border.middle_left, @border.top, @border.middle, @border.middle_right) << '\n' if border_header?
      end
    end

    private def row(index : Int32, count : Int32, overflow : Bool) : String
      has_headers = !@headers.empty?
      height = overflow ? @overflow_height : @heights[index + (has_headers ? 1 : 0)]
      left = side(@border.left, height)
      cells = [] of String
      cells << left if border_left?
      count.times do |c|
        cell = overflow ? "…" : at(index, c)
        cs = style(index, c)
        cell = truncate_cell(cell, index, c) unless wrap?
        cells << cs.height(height - cs.vertical_margins)
          .max_height(height)
          .width(@widths[c] - cs.horizontal_margins)
          .max_width(@widths[c])
          .render(cell)
        cells << left if c < count - 1 && border_column?
      end
      cells << side(@border.right, height) if border_right?
      cells.map! { |c| c.rstrip('\n') }
      String.build do |io|
        io << TUIUtil.join_horizontal(Pos::TOP, cells) << '\n'
        if border_row? && !overflow && index < @rows.size - 1
          io << edge(@border.middle_left, @border.bottom, @border.middle, @border.middle_right) << '\n'
        end
      end
    end

    private def truncate_cell(cell : String, row : Int32, col : Int32) : String
      has_headers = !@headers.empty?
      height = row == HEADER_ROW ? 1 : @heights[row + (has_headers ? 1 : 0)]
      cs = style(row, col)
      length = @widths[col] * height - cs.horizontal_padding - cs.horizontal_margins
      Ansi.truncate(cell, length, "…")
    end

    private def resize : Nil
      r = Resizer.new(self, @width, @height, @headers, @rows)
      r.y_offset = @y_offset
      @widths, @heights = r.optimized_widths
      @first_visible, @last_visible, @overflow_height = r.visible_row_indexes
    end

    # Port of lipgloss's table resizer.
    private class Resizer
      class Column
        property index : Int32
        property min : Int32
        property max : Int32
        property median : Int32 = 0
        getter lengths = [] of Int32
        property x_padding : Int32 = 0
        property fixed_width : Int32 = 0

        def initialize(@index, @min, @max)
        end
      end

      property y_offset = 0

      @all_rows : Array(Array(String))
      @columns = [] of Column
      @row_heights = [] of Int32
      @y_paddings : Array(Array(Int32))

      def initialize(@table : Table, @table_width : Int32, @table_height : Int32, @headers : Array(String), rows : Array(Array(String)))
        @all_rows = @headers.empty? ? rows : [@headers] + rows
        @all_rows.each do |row|
          row.each_with_index do |cell, i|
            len = Ansi.max_line_width(cell)
            if @columns.size <= i
              @columns << Column.new(i, len, len)
              next
            end
            col = @columns[i]
            col.lengths << len
            col.min = Math.min(col.min, len)
            col.max = Math.max(col.max, len)
          end
        end
        @columns.each do |col|
          col.median = Resizer.median(col.lengths)
        end

        @y_paddings = Array.new(@all_rows.size) { [] of Int32 }
        @row_heights = default_row_heights
        has_headers = !@headers.empty?
        @all_rows.each_with_index do |row, i|
          @y_paddings[i] = Array.new(row.size, 0)
          row.each_index do |j|
            column = @columns[j]
            style = @table.style_func.call(has_headers ? i - 1 : i, j)
            column.x_padding = Math.max(column.x_padding, style.horizontal_frame_size)
            column.fixed_width = Math.max(column.fixed_width, style.width)
            @row_heights[i] = Math.max(@row_heights[i], style.height)
            @y_paddings[i][j] = style.vertical_frame_size
          end
        end
        @table_width = max_char_count + total_horizontal_padding + total_horizontal_border if @table_width <= 0
      end

      def self.median(n : Array(Int32)) : Int32
        return 0 if n.empty?
        n = n.sort
        if n.size.even?
          h = n.size // 2
          (n[h - 1] + n[h]) // 2
        else
          n[n.size // 2]
        end
      end

      def optimized_widths : {Array(Int32), Array(Int32)}
        widths = max_total <= @table_width ? expand_table_width : shrink_table_width
        {widths, @row_heights}
      end

      private def expand_table_width : Array(Int32)
        widths = max_column_widths
        loop do
          break if widths.sum + total_horizontal_border >= @table_width
          idx = 0
          shortest = Int32::MAX
          widths.each_with_index do |w, j|
            next if w == @columns[j].fixed_width
            if w < shortest
              shortest = w
              idx = j
            end
          end
          widths[idx] += 1
        end
        expand_row_heights(widths)
        widths
      end

      private def shrink_table_width : Array(Int32)
        widths = max_column_widths
        shrink_biggest = ->(very_big_only : Bool) do
          loop do
            break if widths.sum + total_horizontal_border <= @table_width
            idx = -Int32::MAX
            big = -Int32::MAX
            widths.each_with_index do |w, j|
              next if w == @columns[j].fixed_width
              if very_big_only
                if w >= @table_width // 2 && w > big
                  big = w
                  idx = j
                end
              elsif w > big
                big = w
                idx = j
              end
            end
            break if idx < 0 || widths[idx] == 0
            widths[idx] -= 1
          end
        end
        shrink_biggest.call(true)
        loop do
          break if widths.sum + total_horizontal_border <= @table_width
          biggest = -Int32::MAX
          idx = -Int32::MAX
          widths.each_with_index do |w, j|
            next if w == @columns[j].fixed_width
            diff = w - @columns[j].median
            if diff > 0 && diff > biggest
              biggest = diff
              idx = j
            end
          end
          break if idx <= 0 || widths[idx] == 0
          widths[idx] -= 1
        end
        shrink_biggest.call(false)
        expand_row_heights(widths)
        widths
      end

      private def expand_row_heights(widths : Array(Int32)) : Nil
        @row_heights = default_row_heights
        return unless @table.wrap?
        has_headers = !@headers.empty?
        @all_rows.each_with_index do |row, i|
          row.each_with_index do |cell, j|
            if has_headers && i == 0
              @row_heights[i] = 1 + y_padding(i, j)
              next
            end
            h = content_height(cell, widths[j] - x_padding(j)) + y_padding(i, j)
            @row_heights[i] = Math.max(@row_heights[i], h)
          end
        end
      end

      private def default_row_heights : Array(Int32)
        Array.new(@all_rows.size) { |i| Math.max(@row_heights[i]? || 0, 1) }
      end

      private def max_column_widths : Array(Int32)
        @columns.map { |c| c.fixed_width > 0 ? c.fixed_width : c.max + x_padding(c.index) }
      end

      private def max_char_count : Int32
        @columns.sum { |c| c.fixed_width > 0 ? c.fixed_width - x_padding(c.index) : c.max }
      end

      private def max_total : Int32
        max_column_widths.sum
      end

      private def total_horizontal_padding : Int32
        @columns.sum(&.x_padding)
      end

      private def x_padding(j : Int32) : Int32
        @columns[j]?.try(&.x_padding) || 0
      end

      private def y_padding(i : Int32, j : Int32) : Int32
        @y_paddings[i]?.try(&.[j]?) || 0
      end

      private def total_horizontal_border : Int32
        b = ->(x : Bool) { x ? 1 : 0 }
        b.call(@table.border_left?) + b.call(@table.border_right?) + (@columns.size - 1) * b.call(@table.border_column?)
      end

      private def content_height(content : String, width : Int32) : Int32
        return 1 if width == 0
        content.gsub("\r\n", "\n").split('\n').sum { |line| Ansi.wrap(line, width).count('\n') + 1 }
      end

      def visible_row_indexes : {Int32, Int32, Int32}
        return {0, -2, 0} unless @table_height > 0
        b = ->(x : Bool) { x ? 1 : 0 }
        has_headers = !@headers.empty?
        hh = b.call(has_headers)
        border_row = b.call(@table.border_row?)
        last_index = @all_rows.size - 1 - hh
        available = @table_height - b.call(@table.border_top?) - b.call(@table.border_bottom?) -
                    (has_headers ? @row_heights[0] : 0) - b.call(has_headers && @table.border_header?)
        available += border_row
        first = @y_offset
        last = first - 1
        while available > 0 && last < last_index
          row = @row_heights[last + 1 + hh] + border_row
          overflow = last + 1 < last_index ? 1 + border_row + y_padding(last + 2, 0) : 0
          break if available - row - overflow < 0
          last += 1
          available -= row
        end
        if last == last_index
          while available > 0 && first > 0
            row = @row_heights[first - 1 + hh] + border_row
            break if available - row < 0
            first -= 1
            available -= row
          end
        end
        return {first, -2, 0} if last >= last_index
        {first, last, 1 + y_padding(last + 1, 0)}
      end
    end
  end
end

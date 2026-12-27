module TUIUtil
  # A rectangle of cells counted from the top left corner, which is 0, 0.
  record Rect, x : Int32, y : Int32, width : Int32, height : Int32 do
    # A side of a rectangle.
    enum Side
      Left
      Right
      Above
      Below

      # Returns the side across.
      def opposite : Side
        case self
        in .left?  then Right
        in .right? then Left
        in .above? then Below
        in .below? then Above
        end
      end
    end

    def right : Int32
      x + width
    end

    def bottom : Int32
      y + height
    end

    def empty? : Bool
      width <= 0 || height <= 0
    end

    def contains?(px : Int32, py : Int32) : Bool
      px >= x && py >= y && px < right && py < bottom
    end

    # :nodoc:
    def center_x : Int32
      x + width // 2
    end

    # :nodoc:
    def center_y : Int32
      y + height // 2
    end

    # Returns the rectangle less the given number of cells on each side.
    def inset(top : Int32, right : Int32, bottom : Int32, left : Int32) : Rect
      Rect.new(x + left, y + top, Math.max(0, width - left - right), Math.max(0, height - top - bottom))
    end

    # Returns the rectangle moved by *dx* columns and *dy* rows.
    def translate(dx : Int32, dy : Int32) : Rect
      Rect.new(x + dx, y + dy, width, height)
    end

    # Returns the cells shared with *other*, which is an empty rectangle when there are none.
    def intersect(other : Rect) : Rect
      left = Math.max(x, other.x)
      top = Math.max(y, other.y)
      Rect.new(left, top, Math.max(0, Math.min(right, other.right) - left),
        Math.max(0, Math.min(bottom, other.bottom) - top))
    end

    # Returns the smallest rectangle around both. An empty one adds nothing.
    def union(other : Rect) : Rect
      return self if other.empty?
      return other if empty?
      left = Math.min(x, other.x)
      top = Math.min(y, other.y)
      Rect.new(left, top, Math.max(right, other.right) - left, Math.max(bottom, other.bottom) - top)
    end

    # Returns a rectangle of *width* by *height* cells in the middle, cut to this one.
    def center(width : Int32, height : Int32) : Rect
      width = width.clamp(0, Math.max(0, @width))
      height = height.clamp(0, Math.max(0, @height))
      Rect.new(x + (@width - width) // 2, y + (@height - height) // 2, width, height)
    end

    # Returns the rectangle moved to lie within *area*, and cut when it is larger.
    def clamp(area : Rect) : Rect
      width = @width.clamp(0, Math.max(0, area.width))
      height = @height.clamp(0, Math.max(0, area.height))
      Rect.new(Math.max(area.x, Math.min(x, area.right - width)),
        Math.max(area.y, Math.min(y, area.bottom - height)), width, height)
    end

    # Returns the place within *area* for a popup of *width* by *height* cells on *side* of this rectangle.
    #
    # The popup goes to the opposite side when only that has room, or more of it. It is moved and cut to lie within
    # *area*, so it covers this rectangle when neither side has room.
    #
    # ```
    # button = TUIUtil::Rect.new(2, 9, 6, 1)
    # button.anchor(10, 4, TUIUtil::Rect.new(0, 0, 40, 10)) # => Rect(@x=2, @y=5, @width=10, @height=4)
    # ```
    def anchor(width : Int32, height : Int32, area : Rect, side : Side = Side::Below) : Rect
      popup = Rect.new(x, y, width, height).clamp(area)
      width, height = popup.width, popup.height
      need = side.left? || side.right? ? width : height
      room = room(side, area)
      side = side.opposite if room < need && room(side.opposite, area) > room
      place = case side
              in .left?  then Rect.new(x - width, y, width, height)
              in .right? then Rect.new(right, y, width, height)
              in .above? then Rect.new(x, y - height, width, height)
              in .below? then Rect.new(x, bottom, width, height)
              end
      place.clamp(area)
    end

    private def room(side : Side, area : Rect) : Int32
      case side
      in .left?  then x - area.x
      in .right? then area.right - right
      in .above? then y - area.y
      in .below? then area.bottom - bottom
      end
    end
  end

  # The share of a layout a part takes: a number of cells, a ratio of the room, or a weighted part of what is left.
  #
  # Each kind takes a *min* and *max* number of cells; the larger *min* wins when they conflict.
  struct Size
    enum Kind
      Cells
      Ratio
      Fill
    end

    getter kind : Kind
    getter value : Float64
    getter min : Int32
    getter max : Int32?

    def initialize(@kind : Kind, @value : Float64, *, @min : Int32 = 0, @max : Int32? = nil)
    end

    # Returns a size of *n* cells.
    def self.cells(n : Int32, *, min : Int32 = 0, max : Int32? = nil) : Size
      new(Kind::Cells, n.to_f, min: min, max: max)
    end

    # Returns a size of *share* (0 to 1) of the room.
    def self.ratio(share : Float64, *, min : Int32 = 0, max : Int32? = nil) : Size
      new(Kind::Ratio, share, min: min, max: max)
    end

    # Returns a size taking *weight* parts of the room the other sizes leave.
    def self.fill(weight : Float64 = 1.0, *, min : Int32 = 0, max : Int32? = nil) : Size
      new(Kind::Fill, weight, min: min, max: max)
    end

    # :nodoc:
    def with(value : Float64) : Size
      Size.new(@kind, value, min: @min, max: @max)
    end

    # :nodoc:
    def limit(length : Int32) : Int32
      if m = @max
        length = Math.min(length, m)
      end
      Math.max(length, @min)
    end
  end

  # The direction a layout places its parts in.
  enum Axis
    # Side by side.
    Row
    # One above the other.
    Column
  end

  # Computes the lengths and places of parts.
  module Layout
    # What happens to cells that no part takes, because every part has its size or its maximum.
    enum Justify
      # The last parts without a maximum take them.
      Stretch
      # They stay free after the parts.
      Start
      # They stay free on both sides of the parts.
      Center
      # They stay free before the parts.
      End
      # They widen the gaps. A single part stays at the start.
      Between
    end

    # The cells where columns and rows cross. See `Layout.grid`.
    struct Grid
      # :nodoc:
      def initialize(@columns : Array({Int32, Int32}), @rows : Array({Int32, Int32}))
      end

      # Returns the place of the cell at *column* and *row*, which count from 0, spanning *columns* and *rows* and the
      # gaps between them.
      #
      # Raises `IndexError` when the cell is not wholly in the grid.
      def cell(column : Int32, row : Int32, *, columns : Int32 = 1, rows : Int32 = 1) : Rect
        x, width = span(@columns, column, columns)
        y, height = span(@rows, row, rows)
        Rect.new(x, y, width, height)
      end

      private def span(parts : Array({Int32, Int32}), first : Int32, count : Int32) : {Int32, Int32}
        raise IndexError.new if first < 0 || count < 1 || first + count > parts.size
        start = parts[first][0]
        last, length = parts[first + count - 1]
        {start, last + length - start}
      end
    end

    # Returns the place in *area* of each of *sizes*, laid out along *axis* with *gap* cells between each two.
    #
    # ```
    # screen = TUIUtil::Rect.new(0, 0, 80, 24)
    # side, main = TUIUtil::Layout.split(screen, :row, [TUIUtil::Size.cells(20), TUIUtil::Size.fill])
    # ```
    def self.split(area : Rect, axis : Axis, sizes : Array(Size), gap : Int32 = 1,
                   justify : Justify = Justify::Stretch) : Array(Rect)
      case axis
      in .row?
        spans(sizes, area.x, area.width, gap, justify).map { |(x, width)| Rect.new(x, area.y, width, area.height) }
      in .column?
        spans(sizes, area.y, area.height, gap, justify).map { |(y, height)| Rect.new(area.x, y, area.width, height) }
      end
    end

    # Returns the grid that *columns* and *rows* form in *area*, with *gap* cells between columns and *row_gap*
    # between rows.
    #
    # ```
    # fill = TUIUtil::Size.fill
    # grid = TUIUtil::Layout.grid(TUIUtil::Rect.new(0, 0, 21, 10), [fill, fill], [fill, fill])
    # grid.cell(1, 0)             # => Rect(@x=11, @y=0, @width=10, @height=5)
    # grid.cell(0, 1, columns: 2) # => Rect(@x=0, @y=5, @width=21, @height=5)
    # ```
    def self.grid(area : Rect, columns : Array(Size), rows : Array(Size), *, gap : Int32 = 1, row_gap : Int32 = 0,
                  justify : Justify = Justify::Stretch) : Grid
      Grid.new(spans(columns, area.x, area.width, gap, justify), spans(rows, area.y, area.height, row_gap, justify))
    end

    # Returns the places of items of *widths* cells that fill *area* row by row, each *height* cells high.
    #
    # Items wider than *area* are cut. Rows go on past the bottom of *area*, so the bottom of the last item tells the
    # height they need.
    def self.flow(area : Rect, widths : Array(Int32), *, height : Int32 = 1, gap : Int32 = 1,
                  row_gap : Int32 = 0) : Array(Rect)
      x, y = area.x, area.y
      widths.map do |width|
        width = width.clamp(0, Math.max(0, area.width))
        if x > area.x && x + width > area.right
          x = area.x
          y += height + row_gap
        end
        place = Rect.new(x, y, width, height)
        x += width + gap
        place
      end
    end

    # Returns the index of the rectangle nearest to the one at *index* on its *side*, or nil when there is none.
    #
    # The smaller distance between the facing edges wins, then the smaller one between the middles. Empty rectangles
    # are passed over.
    def self.neighbour(rects : Array(Rect), index : Int32, side : Rect::Side) : Int32?
      from = rects[index]
      best = nil
      best_score = {Int32::MAX, Int32::MAX}
      rects.each_with_index do |rect, i|
        next if i == index || rect.empty?
        away = case side
               in .left?  then from.x - rect.right
               in .right? then rect.x - from.right
               in .above? then from.y - rect.bottom
               in .below? then rect.y - from.bottom
               end
        next if away < 0
        aside = side.left? || side.right? ? rect.center_y - from.center_y : rect.center_x - from.center_x
        score = {away, aside.abs}
        next unless (score <=> best_score) < 0
        best = i
        best_score = score
      end
      best
    end

    # Returns the length of each of *sizes* in *total* cells, less *gap* cells between each two.
    #
    # When the minimums don't fit, the earlier sizes get theirs first.
    def self.lengths(sizes : Array(Size), total : Int32, gap : Int32 = 1) : Array(Int32)
      lengths, rest = settle(sizes, total, gap)
      stretch(sizes, lengths, rest)
      lengths
    end

    # Returns whether *total* cells, less *gap* cells between each two, have room for every one of *sizes*: all the
    # cells of a fixed size, and the minimum of a ratio or a fill.
    #
    # Use it to pick another arrangement when a split would starve its later parts.
    #
    # ```
    # sizes = [TUIUtil::Size.cells(20), TUIUtil::Size.fill(min: 40)]
    # TUIUtil::Layout.fits?(sizes, 61) # => true
    # TUIUtil::Layout.fits?(sizes, 60) # => false
    # ```
    def self.fits?(sizes : Array(Size), total : Int32, gap : Int32 = 1) : Bool
      return true if sizes.empty?
      return false if total < gap * (sizes.size - 1)
      lengths, _ = settle(sizes, total, gap)
      sizes.each_with_index.all? do |size, i|
        lengths[i] >= (size.kind.cells? ? size.limit(size.value.to_i) : size.min)
      end
    end

    # Returns the places in *area* of tabs of *widths* cells side by side, scrolled so that the one at *active* shows.
    #
    # Tabs out of view get an empty rectangle, and one that reaches past the right edge is cut. Raises `IndexError`
    # when there is no tab at *active*.
    #
    # ```
    # bar = TUIUtil::Rect.new(0, 0, 10, 1)
    # TUIUtil::Layout.tabs(bar, [4, 4, 4], 2).map(&.width) # => [0, 4, 4]
    # ```
    def self.tabs(area : Rect, widths : Array(Int32), active : Int32?, *, gap : Int32 = 1) : Array(Rect)
      room = Math.max(0, area.width)
      widths = widths.map(&.clamp(0, room))
      first = active ? first_tab(widths, active, room, gap) : 0
      edge = area.x + room
      x = area.x
      widths.map_with_index do |width, i|
        next Rect.new(area.x, area.y, 0, area.height) if i < first
        start = Math.min(x, edge)
        x += width + gap
        Rect.new(start, area.y, Math.min(width, edge - start), area.height)
      end
    end

    # Returns the places in *area* of *count* title rows and of the body, which opens below the title at *active*.
    #
    # The body is empty when *active* is nil. Returns nil when *area* is too low for the titles and a row of the body;
    # `.tabs` needs only one row. Raises `IndexError` when there is no title at *active*.
    #
    # ```
    # titles, body = TUIUtil::Layout.stack(TUIUtil::Rect.new(0, 0, 20, 10), 3, 1) || return
    # titles.map(&.y) # => [0, 1, 9]
    # body            # => Rect(@x=0, @y=2, @width=20, @height=7)
    # ```
    def self.stack(area : Rect, count : Int32, active : Int32?) : {Array(Rect), Rect}?
      raise IndexError.new if active && !(0 <= active < count)
      return nil if area.height < (active ? count + 1 : count)
      height = active ? area.height - count : 0
      above = active ? active + 1 : count
      titles = Array.new(count) do |i|
        Rect.new(area.x, area.y + i + (i < above ? 0 : height), area.width, 1)
      end
      {titles, Rect.new(area.x, area.y + above, area.width, height)}
    end

    # Returns the first tab to show so that those up to *active* fit in *room* cells.
    private def self.first_tab(widths : Array(Int32), active : Int32, room : Int32, gap : Int32) : Int32
      raise IndexError.new unless 0 <= active < widths.size
      first = active
      used = widths[active]
      while first > 0 && used + gap + widths[first - 1] <= room
        first -= 1
        used += gap + widths[first]
      end
      first
    end

    # Returns the first cell and the length of each of *sizes* in *total* cells from *start*.
    private def self.spans(sizes : Array(Size), start : Int32, total : Int32, gap : Int32,
                           justify : Justify) : Array({Int32, Int32})
      lengths, rest = settle(sizes, total, gap)
      stretch(sizes, lengths, rest) if justify.stretch?
      at = start
      at += rest // 2 if justify.center?
      at += rest if justify.end?
      # Gaps that don't fit would push parts out.
      edge = start + Math.max(0, total)
      lengths.map_with_index do |length, i|
        free = justify.between? && i > 0 ? rest * i // (lengths.size - 1) : 0
        span = {Math.min(at + free, edge), length}
        at += length + gap
        span
      end
    end

    # Returns the length of each of *sizes* within its limits, and the cells left over.
    private def self.settle(sizes : Array(Size), total : Int32, gap : Int32) : {Array(Int32), Int32}
      return {[] of Int32, 0} if sizes.empty?
      room = Math.max(0, total - gap * (sizes.size - 1))
      rest = room
      lengths = sizes.map do |s|
        len = s.min.clamp(0, rest)
        rest -= len
        len
      end
      sizes.each_with_index do |s, i|
        next if s.kind.fill?
        want = s.limit(s.kind.cells? ? s.value.to_i : (room * s.value).floor.to_i)
        grow = (want - lengths[i]).clamp(0, rest)
        lengths[i] += grow
        rest -= grow
      end
      {lengths, share(sizes, lengths, rest)}
    end

    # Gives *rest* cells to the last of *sizes* that may grow.
    private def self.stretch(sizes : Array(Size), lengths : Array(Int32), rest : Int32) : Nil
      (sizes.size - 1).downto(0) do |i|
        break if rest == 0
        max = sizes[i].max
        grow = max ? (Math.max(max, sizes[i].min) - lengths[i]).clamp(0, rest) : rest
        lengths[i] += grow
        rest -= grow
      end
    end

    # Shares *rest* cells among the fills of *sizes* by weight, on top of the minimums already in *lengths*, and
    # returns the cells their maximums leave over. Each pass settles the fills a limit binds and shares again among
    # the others; settling only the side that is further off keeps the outcome independent of the order.
    private def self.share(sizes : Array(Size), lengths : Array(Int32), rest : Int32) : Int32
      open = sizes.each_index.select { |i| sizes[i].kind.fill? }.to_a
      pool = rest + open.sum { |i| lengths[i] }
      until open.empty?
        weight = open.sum { |i| sizes[i].value }
        left = pool
        off = 0
        shares = open.map_with_index do |i, n|
          len = n == open.size - 1 ? left : (weight > 0 ? (pool * sizes[i].value / weight).floor.to_i : 0)
          left -= len
          # The granted minimum, which is less than the wanted one when there is too little room.
          bound = Math.max(lengths[i], Math.min(len, sizes[i].max || len))
          off += bound - len
          {i, len, bound}
        end
        settled = shares.select { |(_, len, bound)| off == 0 || (off > 0 ? bound > len : bound < len) }
        settled.each do |(i, _, bound)|
          lengths[i] = bound
          pool -= bound
          open.delete(i)
        end
      end
      pool
    end

    # Returns *sizes* with the divider between parts *before* and *after* moved so that the first is *length* cells
    # long, or as near as their limits allow. Returns nil when nothing changes.
    #
    # *lengths* are the current lengths of all parts and *room* is the number of cells they share, without gaps.
    # Parts marked in *folded* keep their weight.
    def self.resize(sizes : Array(Size), lengths : Array(Int32), before : Int32, after : Int32, length : Int32,
                    room : Int32, folded : Array(Bool)? = nil) : Array(Size)?
      first, second = sizes[before], sizes[after]
      both = lengths[before] + lengths[after]
      low = Math.max(Math.max(first.min, 1), both - (second.max || both))
      high = Math.min(both - Math.max(second.min, 1), first.max || both)
      return nil if low > high
      length = length.clamp(low, high)
      return nil if length == lengths[before]
      result = first.kind.fill? || second.kind.fill? ? weigh(sizes, lengths, folded) : sizes.dup
      result[before] = sized(first, length, room)
      result[after] = sized(second, both - length, room)
      result
    end

    # Returns *sizes* with the weight of every fill set to its length, so that changing one leaves the others alone.
    private def self.weigh(sizes : Array(Size), lengths : Array(Int32), folded : Array(Bool)?) : Array(Size)
      open = sizes.each_index.select { |i| sizes[i].kind.fill? && !folded.try(&.[i]) }.to_a
      weights = open.sum(0.0) { |i| sizes[i].value }
      return sizes.dup unless weights > 0
      scale = open.sum { |i| lengths[i] } / weights
      sizes.map_with_index do |size, i|
        next size unless size.kind.fill?
        size.with(folded.try(&.[i]) ? size.value * scale : lengths[i].to_f)
      end
    end

    private def self.sized(size : Size, length : Int32, room : Int32) : Size
      return size.with(length.to_f) unless size.kind.ratio? && room > 0
      share = length / room
      # The layout rounds down.
      while (room * share).floor < length
        share = share.next_float
      end
      size.with(share)
    end

    # Returns *view* as *height* lines of *width* cells, cut or padded, each ending its styles.
    def self.fit(view : String, width : Int32, height : Int32) : Array(String)
      lines = view.split('\n')
      Array.new(Math.max(0, height)) do |i|
        line = lines[i]? || ""
        w = Ansi.width(line)
        if w > width
          line = Ansi.truncate(line, width)
          w = Ansi.width(line)
        end
        pad = " " * Math.max(0, width - w)
        line.includes?('\e') ? "#{line}\e[0m#{pad}" : line + pad
      end
    end
  end
end

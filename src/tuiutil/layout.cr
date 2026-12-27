module TUIUtil
  # A rectangle of cells counted from the top left corner, which is 0, 0.
  record Rect, x : Int32, y : Int32, width : Int32, height : Int32 do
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

    # :nodoc:
    def inset(top : Int32, right : Int32, bottom : Int32, left : Int32) : Rect
      Rect.new(x + left, y + top, Math.max(0, width - left - right), Math.max(0, height - top - bottom))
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

  # Computes the lengths of parts placed next to each other.
  module Layout
    # Returns the length of each of *sizes* in *total* cells, less *gap* cells between each two.
    #
    # When the minimums don't fit, the earlier sizes get theirs first.
    def self.lengths(sizes : Array(Size), total : Int32, gap : Int32 = 1) : Array(Int32)
      return [] of Int32 if sizes.empty?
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
      rest = share(sizes, lengths, rest)
      (sizes.size - 1).downto(0) do |i|
        break if rest == 0
        max = sizes[i].max
        grow = max ? (Math.max(max, sizes[i].min) - lengths[i]).clamp(0, rest) : rest
        lengths[i] += grow
        rest -= grow
      end
      lengths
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

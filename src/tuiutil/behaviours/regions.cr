module TUIUtil
  # Maps the cells of a view to the parts drawn there, so that all mouse behaviours agree on what is where.
  #
  # Coordinates count from 0 in the view of the component that owns the regions. Fill them anew in every `Model#view`:
  #
  # ```
  # regions = TUIUtil::Regions(Symbol).new
  # regions.add(:save, 0, 0, 8, 1)
  # regions.at(3, 0) # => :save
  # ```
  class Regions(T)
    private record Region(T), id : T, rect : Rect

    @regions = [] of Region(T)

    # Adds the rectangle of *id*; it covers those added before.
    def add(id : T, x : Int32, y : Int32, width : Int32, height : Int32) : Nil
      add(id, Rect.new(x, y, width, height))
    end

    # :ditto:
    def add(id : T, rect : Rect) : Nil
      @regions << Region(T).new(id, rect)
    end

    # Returns the rectangle last added for *id*, or nil.
    def rect(id : T) : Rect?
      @regions.reverse_each { |region| return region.rect if region.id == id }
      nil
    end

    # Returns the part at column *x* and row *y*, or nil.
    def at(x : Int32, y : Int32) : T?
      @regions.reverse_each { |region| return region.id if region.rect.contains?(x, y) }
      nil
    end

    # Returns the part under the pointer of *msg*, or nil.
    def at(msg : PointerMsg) : T?
      at(msg.x, msg.y)
    end

    # Forgets every part.
    def clear : Nil
      @regions.clear
    end
  end
end

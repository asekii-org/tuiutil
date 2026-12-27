module TUIUtil
  # Moves the focus around a ring of items with tab and shift+tab.
  #
  # ```
  # focus = TUIUtil::Focus.new([:name, :email])
  # focus.next
  # focus.current # => :email
  # ```
  class Focus(T)
    enum Result
      # The message is no focus key.
      Ignored
      # The focus had nowhere else to go.
      Stayed
      # Another item has the focus.
      Moved
    end

    getter items : Array(T)

    @index : Int32?
    @outer = [] of {Array(T), Int32?}

    # Focuses the first of *items*.
    def initialize(@items : Array(T))
      @index = @items.empty? ? nil : 0
    end

    # Returns the item with the focus, or nil.
    def current : T?
      @index.try { |index| @items[index] }
    end

    # Returns whether *item* has the focus.
    def current?(item : T) : Bool
      @index.try { |index| @items[index] == item } || false
    end

    # Replaces the items; the focus stays on its item, or is lost when that is gone.
    def items=(items : Array(T)) : Array(T)
      focused = @index.try { |index| {@items[index]} }
      @items = items
      @index = focused.try { |(item)| items.index(item) }
      items
    end

    # Moves the focus for tab and shift+tab.
    def handle(msg : Msg) : Result
      return Result::Ignored unless msg.is_a?(KeyMsg)
      case msg.key.to_s
      when "tab"       then self.next
      when "shift+tab" then previous
      else                  Result::Ignored
      end
    end

    # Focuses the item after the current one, or the first.
    def next : Result
      step(@index || -1, 1)
    end

    # Focuses the item before the current one, or the last.
    def previous : Result
      step(@index || 0, -1)
    end

    # Focuses the nearest item on *side* of the current one. The block returns the rectangle of an item, or nil when it
    # is not on screen.
    #
    # ```
    # focus.move(:left) { |item| regions.rect(item) }
    # ```
    def move(side : Rect::Side, & : T -> Rect?) : Result
      index = @index || return Result::Stayed
      rects = @items.map { |item| (yield item) || Rect.new(0, 0, 0, 0) }
      return Result::Stayed if rects[index].empty?
      @index = Layout.neighbour(rects, index, side) || return Result::Stayed
      Result::Moved
    end

    # Focuses *item* and returns whether it is one of the items.
    def focus(item : T) : Bool
      index = @items.index(item) || return false
      @index = index
      true
    end

    # Takes the focus from every item.
    def blur : Nil
      @index = nil
    end

    # Keeps the focus within *items*, as in a dialog, until `#release`.
    def trap(items : Array(T)) : Nil
      @outer << {@items, @index}
      @items = items
      @index = items.empty? ? nil : 0
    end

    # Ends the last `#trap`, gives the focus back and returns whether there was one.
    def release : Bool
      outer = @outer.pop? || return false
      @items, @index = outer
      true
    end

    private def step(from : Int32, by : Int32) : Result
      return Result::Stayed if @items.empty?
      index = (from + by) % @items.size
      return Result::Stayed if index == @index
      @index = index
      Result::Moved
    end
  end
end

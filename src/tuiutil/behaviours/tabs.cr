module TUIUtil
  # Keeps a row of tabs and which of them is active. The active tab stays the same item when others come, go or move.
  #
  # ```
  # tabs = TUIUtil::Tabs.new(["one", "two", "three"])
  # tabs.activate("two")
  # tabs.close("one")
  # tabs.active # => "two"
  # tabs.close("two")
  # tabs.active # => "three"
  # ```
  class Tabs(T)
    # Returns the place of the active tab, or nil when there are no tabs.
    getter index : Int32?

    @items : Array(T)

    # Opens *items*, which must differ from each other, and activates the first.
    def initialize(items : Array(T) = [] of T)
      @items = items.dup
      @index = @items.empty? ? nil : 0
    end

    # Returns the tabs in order. Change them through `#open`, `#close` and `#move` only.
    def items : Array(T)
      @items
    end

    # Returns the active tab, or nil when there are no tabs.
    def active : T?
      @index.try { |index| @items[index] }
    end

    # Returns whether *item* is the active tab.
    def active?(item : T) : Bool
      @index.try { |index| @items[index] == item } || false
    end

    # Activates *item*, first adding it after the active tab when it is not open yet.
    def open(item : T) : Nil
      return if activate(item)
      index = @index.try(&.+(1)) || 0
      @items.insert(index, item)
      @index = index
    end

    # Closes *item* and returns whether it was open. When it was active, the tab after it becomes active, or the one
    # before it when it was the last.
    def close(item : T) : Bool
      at = @items.index(item) || return false
      @items.delete_at(at)
      if index = @index
        index -= 1 if at < index || index == @items.size
        @index = @items.empty? ? nil : index
      end
      true
    end

    # Activates *item* and returns whether it is open.
    def activate(item : T) : Bool
      @index = @items.index(item) || return false
      true
    end

    # Activates the tab after the active one, or the first, and returns whether that is another tab.
    def next : Bool
      step(1)
    end

    # Activates the tab before the active one, or the last, and returns whether that is another tab.
    def previous : Bool
      step(-1)
    end

    # Moves *item* to place *to*, or as near as there are places, and returns whether the order changed.
    def move(item : T, to : Int32) : Bool
      from = @items.index(item) || return false
      to = to.clamp(0, @items.size - 1)
      return false if from == to
      @items.insert(to, @items.delete_at(from))
      @index = @index.try do |index|
        if index == from
          to
        elsif from < index <= to
          index - 1
        elsif to <= index < from
          index + 1
        else
          index
        end
      end
      true
    end

    private def step(by : Int32) : Bool
      index = @index || return false
      @index = (index + by) % @items.size
      @index != index
    end
  end
end

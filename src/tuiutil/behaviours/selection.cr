module TUIUtil
  # Moves a cursor over a list and marks items in it.
  #
  # Items are known by index. The cursor passes over disabled ones.
  #
  # ```
  # selection = TUIUtil::Selection.new(items.size) { |index| !items[index].disabled? }
  # selection.handle(msg)
  # items[selection.cursor || 0]
  # ```
  class Selection
    enum Result
      # The message is no key of the selection.
      Ignored
      # The key had no effect, as at the end of the list.
      Stayed
      # The cursor is on another item.
      Moved
      # An item was marked or unmarked.
      Toggled
    end

    getter size : Int32
    # The item under the cursor; nil when none can have it.
    getter cursor : Int32? = nil
    # How many items can be marked.
    getter limit : Int32
    # Whether single steps go on at the other end of the list.
    getter? wrap : Bool
    # How many items page up and page down move by, usually the rows that show; 0 ignores both keys.
    property page : Int32 = 0

    @marked = Set(Int32).new
    # Where the range being marked starts, and the marks there were before it.
    @anchor : Int32? = nil
    @kept = Set(Int32).new
    @enabled : (Int32 -> Bool)?

    # Puts the cursor on the first item. A *limit* of 0 marks none, `Int32::MAX` any number.
    def initialize(size : Int32 = 0, *, @wrap : Bool = false, @limit : Int32 = 0)
      @size = Math.max(size, 0)
      @enabled = nil
      refresh
    end

    # Puts the cursor on the first item for which *enabled* returns true.
    def initialize(size : Int32 = 0, *, @wrap : Bool = false, @limit : Int32 = 0, &enabled : Int32 -> Bool)
      @size = Math.max(size, 0)
      @enabled = enabled
      refresh
    end

    # Moves the cursor for up, down, home and end, and for page up and page down when `#page` is set; space marks
    # when `#limit` allows it.
    #
    # With shift, the same keys mark the items they pass, as `#extend_to` does, when the limit is above 1.
    def handle(msg : Msg) : Result
      return Result::Ignored unless msg.is_a?(KeyMsg)
      case msg.key.to_s
      when "up"           then move(-1)
      when "down"         then move(1)
      when "home"         then first
      when "end"          then last
      when "pgup"         then page > 0 ? move(-page) : Result::Ignored
      when "pgdown"       then page > 0 ? move(page) : Result::Ignored
      when "space"        then limit > 0 ? toggle : Result::Ignored
      when "shift+up"     then extend_by(-1)
      when "shift+down"   then extend_by(1)
      when "shift+home"   then extend_by(-@size)
      when "shift+end"    then extend_by(@size)
      when "shift+pgup"   then page > 0 ? extend_by(-page) : Result::Ignored
      when "shift+pgdown" then page > 0 ? extend_by(page) : Result::Ignored
      else                     Result::Ignored
      end
    end

    # Moves the cursor by *count* items, up when negative, and stops at the ends unless a single step wraps.
    def move(count : Int32) : Result
      return Result::Stayed if count == 0
      cursor = @cursor || return count > 0 ? first : last
      return place(wrapped(cursor, count)) if wrap? && count.abs == 1
      place(nearest((cursor.to_i64 + count).clamp(0, @size - 1).to_i, count.sign))
    end

    # Moves the cursor to *index*, or to the nearest item that can have it.
    def move_to(index : Int32) : Result
      place(nearest(index.clamp(0, Math.max(@size - 1, 0)), 1))
    end

    # Moves the cursor to *index*, or to the nearest item that can have it, and marks the items from where it was, as
    # for a click with a modifier.
    #
    # Further calls change that range: items that are no longer in it get back the mark they had. Any other move or
    # mark ends it. A range beyond the limit is marked from its start, and with a limit below 2 nothing happens.
    # Returns `Moved` when the cursor moved, whether or not marks changed.
    def extend_to(index : Int32) : Result
      mark_through(nearest(index.clamp(0, Math.max(@size - 1, 0)), 1))
    end

    # Moves the cursor to the first item.
    def first : Result
      place(nearest(0, 1))
    end

    # Moves the cursor to the last item.
    def last : Result
      place(nearest(@size - 1, -1))
    end

    # Marks or unmarks the item at *index*, by default the one under the cursor.
    #
    # At the limit nothing more is marked, except that with a limit of 1 the mark moves.
    def toggle(index : Int32? = @cursor) : Result
      return Result::Stayed if index.nil? || !enabled?(index)
      @anchor = nil
      return Result::Toggled if @marked.delete(index)
      @marked.clear if limit == 1
      return Result::Stayed if @marked.size >= limit
      @marked << index
      Result::Toggled
    end

    # Marks items from the first on, as many as the limit allows.
    def mark_all : Nil
      @anchor = nil
      @size.times do |index|
        break if @marked.size >= limit
        @marked << index if enabled?(index)
      end
    end

    # Unmarks every item.
    def clear : Nil
      @anchor = nil
      @marked.clear
    end

    # Returns whether the item at *index* is marked.
    def marked?(index : Int32) : Bool
      @marked.includes?(index)
    end

    # Returns the marked items in list order.
    def marked : Array(Int32)
      @marked.to_a.sort!
    end

    # Returns whether the list has an item at *index* that can have the cursor.
    def enabled?(index : Int32) : Bool
      return false unless 0 <= index < @size
      enabled = @enabled
      enabled.nil? || enabled.call(index)
    end

    # Changes the length of the list; marks beyond it go, and the cursor stays or moves to the nearest item.
    def size=(size : Int32) : Int32
      @size = Math.max(size, 0)
      @anchor = nil
      @marked.reject! { |index| index >= @size }
      refresh
      @size
    end

    # Moves the cursor off an item that was disabled since.
    def refresh : Nil
      @cursor = nearest((@cursor || 0).clamp(0, Math.max(@size - 1, 0)), 1)
    end

    private def extend_by(count : Int32) : Result
      return Result::Ignored if limit < 2
      cursor = @cursor || return Result::Stayed
      mark_through(nearest((cursor.to_i64 + count).clamp(0, @size - 1).to_i, count.sign))
    end

    # Marks the items between the anchor and *index* and puts the cursor there.
    private def mark_through(index : Int32?) : Result
      return Result::Stayed if limit < 2 || index.nil?
      anchor = @anchor
      unless anchor
        @anchor = anchor = @cursor || index
        @kept = @marked.dup
      end
      marked = @kept.dup
      step = index < anchor ? -1 : 1
      anchor.step(to: index, by: step) do |item|
        break if marked.size >= limit
        marked << item if enabled?(item)
      end
      changed = marked != @marked
      @marked = marked
      moved = index != @cursor
      @cursor = index
      return Result::Moved if moved
      changed ? Result::Toggled : Result::Stayed
    end

    private def place(index : Int32?) : Result
      @anchor = nil
      return Result::Stayed if index == @cursor
      @cursor = index
      Result::Moved
    end

    # The first enabled item from *index* on in *direction*, else the first one the other way.
    private def nearest(index : Int32, direction : Int32) : Int32?
      seek(index, direction) || seek(index, -direction)
    end

    private def seek(index : Int32, direction : Int32) : Int32?
      while 0 <= index < @size
        return index if enabled?(index)
        index += direction
      end
      nil
    end

    private def wrapped(cursor : Int32, by : Int32) : Int32?
      (1..@size).each do |n|
        index = (cursor + by * n) % @size
        return index if enabled?(index)
      end
      nil
    end
  end
end

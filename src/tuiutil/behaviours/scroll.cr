module TUIUtil
  # Keeps the offset of a window over content that is longer than the window.
  class Scroll
    enum Result
      # The message does not scroll.
      Ignored
      # The content is at its end already.
      Stayed
      # The offset changed.
      Scrolled
    end

    # The first visible line.
    getter offset : Int32 = 0
    # How many lines the content has.
    getter size : Int32
    # How many lines the window shows.
    getter height : Int32
    # How many lines the wheel scrolls.
    property step : Int32

    def initialize(size : Int32 = 0, height : Int32 = 0, *, @step : Int32 = 3)
      @size = Math.max(size, 0)
      @height = Math.max(height, 0)
    end

    # Scrolls for the wheel, pgup and pgdown.
    def handle(msg : Msg) : Result
      case msg
      when MouseMsg
        case msg.button
        when .wheel_up?   then by(-@step)
        when .wheel_down? then by(@step)
        else                   Result::Ignored
        end
      when KeyMsg
        case msg.key.to_s
        when "pgup"   then by(-@height)
        when "pgdown" then by(@height)
        else               Result::Ignored
        end
      else
        Result::Ignored
      end
    end

    # Scrolls by *lines*, up when negative.
    def by(lines : Int32) : Result
      to((@offset.to_i64 + lines).clamp(0, limit).to_i)
    end

    # Scrolls to *offset*, or as near as the content allows.
    def to(offset : Int32) : Result
      offset = offset.clamp(0, limit)
      return Result::Stayed if offset == @offset
      @offset = offset
      Result::Scrolled
    end

    # Scrolls as little as needed to show line *index*.
    def show(index : Int32) : Result
      return to(index) if index < @offset
      return to(index - @height + 1) if @height > 0 && index >= @offset + @height
      Result::Stayed
    end

    def size=(size : Int32) : Int32
      @size = Math.max(size, 0)
      to(@offset)
      @size
    end

    def height=(height : Int32) : Int32
      @height = Math.max(height, 0)
      to(@offset)
      @height
    end

    # Returns the visible lines.
    def range : Range(Int32, Int32)
      @offset...Math.min(@offset + @height, @size)
    end

    def at_top? : Bool
      @offset == 0
    end

    def at_bottom? : Bool
      @offset == limit
    end

    private def limit : Int32
      Math.max(@size - @height, 0)
    end
  end
end

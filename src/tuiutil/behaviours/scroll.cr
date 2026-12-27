module TUIUtil
  # Keeps the offset of a window over content that is longer, and optionally wider, than the window.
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

    # The first visible column.
    getter column : Int32 = 0
    # How many columns the content has, 0 when it does not scroll sideways.
    getter columns : Int32 = 0
    # How many columns the window shows.
    getter width : Int32 = 0
    # How many columns the wheel scrolls.
    property column_step : Int32

    def initialize(size : Int32 = 0, height : Int32 = 0, *, @step : Int32 = 3, @column_step : Int32 = 6)
      @size = Math.max(size, 0)
      @height = Math.max(height, 0)
    end

    # Scrolls for the wheel, pgup and pgdown. With shift the wheel scrolls sideways if the content is wide enough.
    def handle(msg : Msg) : Result
      case msg
      when MouseMsg
        wheel(msg)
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

    # Scrolls sideways by *columns*, left when negative.
    def by_columns(columns : Int32) : Result
      to_column((@column.to_i64 + columns).clamp(0, column_limit).to_i)
    end

    # Scrolls sideways to *column*, or as near as the content allows.
    def to_column(column : Int32) : Result
      column = column.clamp(0, column_limit)
      return Result::Stayed if column == @column
      @column = column
      Result::Scrolled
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

    def columns=(columns : Int32) : Int32
      @columns = Math.max(columns, 0)
      to_column(@column)
      @columns
    end

    def width=(width : Int32) : Int32
      @width = Math.max(width, 0)
      to_column(@column)
      @width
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

    # Returns the largest offset.
    def limit : Int32
      Math.max(@size - @height, 0)
    end

    # Returns the largest column offset.
    def column_limit : Int32
      Math.max(@columns - @width, 0)
    end

    # Returns the first cell and the length of the thumb in a scrollbar of *track* cells.
    #
    # The thumb touches an end of the track only when the content is scrolled to that end, and fills the track only
    # when all of the content shows.
    def thumb(track : Int32) : {Int32, Int32}
      length = thumb_length(track)
      free = track - length
      return {0, length} if free <= 0
      start = nearest(@offset, free, limit)
      start = start.clamp(1, free - 1) if free > 1 && !at_top? && !at_bottom?
      {start, length}
    end

    # Returns the offset that puts the first cell of the thumb at *start* in a scrollbar of *track* cells.
    #
    # ```
    # # grabbed is the cell of the thumb that was pressed
    # scroll.to(scroll.offset_at(msg.y - grabbed, track))
    # ```
    def offset_at(start : Int32, track : Int32) : Int32
      free = track - thumb_length(track)
      free <= 0 ? 0 : nearest(start.clamp(0, free), limit, free)
    end

    private def thumb_length(track : Int32) : Int32
      return Math.max(track, 0) if limit == 0 || track <= 1
      nearest(track, @height, @size).clamp(1, track - 1)
    end

    # Returns *value* * *by* / *over*, rounded.
    private def nearest(value : Int32, by : Int32, over : Int32) : Int32
      ((value.to_i64 * by + over // 2) // over).to_i
    end

    private def wheel(msg : MouseMsg) : Result
      columns, lines = msg.wheel_steps
      if columns != 0
        return by_columns(columns * @column_step) if column_limit > 0
        return Result::Ignored if msg.button.wheel_left? || msg.button.wheel_right?
        lines = columns
      end
      lines == 0 ? Result::Ignored : by(lines * @step)
    end
  end
end

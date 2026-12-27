module TUIUtil
  # The terminal's own text cursor, at the cell *x*, *y* of a view.
  #
  # Return one from `Model#text_cursor` to show it. Input methods open their window at this cursor.
  record TextCursor, x : Int32, y : Int32, shape : Shape = Shape::Default, color : Color? = nil do
    # The values are the numbers terminals know the shapes by.
    enum Shape
      # What the user configured in the terminal.
      Default           = 0
      BlinkingBlock     = 1
      Block             = 2
      BlinkingUnderline = 3
      Underline         = 4
      BlinkingBar       = 5
      Bar               = 6
    end

    # Returns a copy *dx* cells to the right and *dy* lines down, as for a model drawn inside another one.
    def offset(dx : Int32, dy : Int32) : TextCursor
      copy_with(x: x + dx, y: y + dy)
    end
  end
end

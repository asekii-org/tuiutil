module TUIUtil
  # Selects text with the mouse: drag to select, click twice for a word, three
  # times for a line, hold shift to extend.
  #
  # *P* is a position in the caller's text and must be comparable, such as an
  # offset or a `{row, column}` tuple. The block returns where the word or line
  # around a position starts and ends.
  #
  # ```
  # selection = TUIUtil::TextSelection(Int32).new
  # selection.handle(msg, offset_at(msg.x, msg.y)) do |offset, unit|
  #   unit.word? ? word_at(offset) : line_at(offset)
  # end
  # selection.range # => {4, 9}
  # ```
  class TextSelection(P)
    # What a drag selects at a time.
    enum Unit
      # Single characters.
      Char
      # Whole words.
      Word
      # Whole lines.
      Line
    end

    # What a mouse event did.
    enum Result
      # The event was not for the selection.
      Ignored
      # A press set a new selection, empty for a single click.
      Started
      # The selection's head moved.
      Extended
      # The button was released with text selected.
      Finished
      # The button was released with nothing selected.
      Clicked
    end

    # Where the selection starts, on the side that stays put.
    getter anchor : P?
    # Where the selection ends, on the side that follows the pointer.
    getter head : P?
    getter unit : Unit = Unit::Char
    getter? dragging = false

    @origin : {P, P}?

    def initialize
      @clicks = ClickCounter.new
    end

    # Handles *msg* with the pointer at *position*, `nil` when it is over no text.
    def handle(msg : MouseMsg, position : P?, & : P, Unit -> {P, P}) : Result
      return Result::Ignored if msg.wheel?
      return finish if msg.release?

      if msg.motion?
        return Result::Ignored if !@dragging || position.nil?
        extend_to(@unit.char? ? {position, position} : yield(position, @unit))
        return Result::Extended
      end

      return Result::Ignored if !msg.button.left? || position.nil?
      @dragging = true
      if msg.shift? && @origin
        @unit = Unit::Char
        extend_to({position, position})
        return Result::Extended
      end

      @unit = Unit.from_value(@clicks.press(msg.x, msg.y) - 1)
      select_unit(@unit.char? ? {position, position} : yield(position, @unit))
      Result::Started
    end

    # Moves the head to *position*, as while the view scrolls under a held
    # button.
    def drag_to(position : P, & : P, Unit -> {P, P}) : Nil
      return unless @dragging
      extend_to(@unit.char? ? {position, position} : yield(position, @unit))
    end

    # Drops the selection and makes *position* the anchor of the next shift-click.
    def place(position : P) : Nil
      @unit = Unit::Char
      select_unit({position, position})
    end

    # Drops the selection and its anchor.
    def clear : Nil
      @origin = @anchor = @head = nil
      @unit = Unit::Char
      @dragging = false
    end

    # Returns the selection's two ends in text order, or `nil` when it is empty.
    def range : {P, P}?
      anchor, head = @anchor, @head
      return if anchor.nil? || head.nil? || anchor == head
      anchor < head ? {anchor, head} : {head, anchor}
    end

    def empty? : Bool
      range.nil?
    end

    private def finish : Result
      return Result::Ignored unless @dragging
      @dragging = false
      empty? ? Result::Clicked : Result::Finished
    end

    private def select_unit(bounds : {P, P}) : Nil
      @origin = bounds
      @anchor, @head = bounds
    end

    # The unit first pressed stays selected, whichever way the pointer goes.
    private def extend_to(bounds : {P, P}) : Nil
      return unless origin = @origin
      if bounds[0] < origin[0]
        @anchor, @head = origin[1], bounds[0]
      else
        @anchor = origin[0]
        @head = bounds[1] < origin[1] ? origin[1] : bounds[1]
      end
    end
  end
end

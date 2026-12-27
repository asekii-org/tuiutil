module TUIUtil
  # Drags the divider between two parts of a layout. *T* names a divider.
  #
  # ```
  # divider = TUIUtil::Divider(Int32).new
  # if divider.handle(msg, index, Axis::Row, lengths[index]).moved?
  #   sizes = Layout.resize(sizes, lengths, index, index + 1, divider.length, room) || sizes
  # end
  # ```
  class Divider(T)
    # What a mouse event did.
    enum Result
      # The event was not for a divider.
      Ignored
      # A press took hold of a divider.
      Grabbed
      # The held divider moved, and `Divider#length` changed.
      Moved
      # The held divider stayed where it was.
      Stayed
      # The button was released.
      Dropped
    end

    # The held divider, or the last one held.
    getter target : T?
    # Length asked for the part before the divider. It can be out of bounds.
    getter length = 0
    getter? dragging = false

    @axis : Axis = Axis::Row
    @offset = 0

    # Handles *msg*, where *target* is the divider under the pointer, *axis* the
    # direction its parts are laid out in and *length* the current length of the
    # part before it. The last two matter only for a press on a divider.
    def handle(msg : MouseMsg, target : T?, axis : Axis = Axis::Row, length : Int32 = 0) : Result
      if @dragging
        return Result::Stayed if msg.wheel?
        moved = move(msg)
        if msg.release?
          @dragging = false
          return Result::Dropped
        end
        return moved ? Result::Moved : Result::Stayed
      end

      return Result::Ignored if target.nil? || !msg.press? || !msg.button.left?
      @target = target
      @axis = axis
      @length = length
      @offset = along(msg) - length
      @dragging = true
      Result::Grabbed
    end

    # Lets go of the divider.
    def cancel : Nil
      @dragging = false
    end

    private def move(msg : MouseMsg) : Bool
      length = along(msg) - @offset
      return false if length == @length
      @length = length
      true
    end

    private def along(msg : MouseMsg) : Int32
      @axis.row? ? msg.x : msg.y
    end
  end
end

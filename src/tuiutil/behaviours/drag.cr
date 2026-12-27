module TUIUtil
  # Follows a target dragged with the left button.
  #
  # The program must be started with `drag: true`. A press alone is no drag, so `Press` can handle the same events.
  class Drag(T)
    enum Result
      # The event does not concern a drag.
      Ignored
      # The pointer left the cell where the button went down.
      Started
      # The pointer moved on to another cell.
      Moved
      # The button was released.
      Dropped
      # The drag ended without a drop.
      Cancelled
    end

    # The target the button went down on; it stays readable after the drop.
    getter source : T? = nil
    # The target under the pointer during a drag, nil over none; it stays readable after the drop.
    getter over : T? = nil
    # The column and row where the button went down.
    getter origin : {Int32, Int32} = {0, 0}
    # The column and row the pointer was last seen at.
    getter position : {Int32, Int32} = {0, 0}
    # Whether a drag is under way.
    getter? dragging : Bool = false

    @held = false

    # Updates the drag for *msg*; *target* is what is under the pointer, nil for nothing.
    def handle(msg : MouseMsg, target : T?) : Result
      return Result::Ignored if msg.wheel?
      return move(msg, target) if msg.motion?
      return release(msg, target) if msg.release?
      cancelled = cancel
      if msg.button.left? && !target.nil?
        @held = true
        @source = target
        @origin = @position = {msg.x, msg.y}
      end
      cancelled ? Result::Cancelled : Result::Ignored
    end

    # Ends the drag without a drop and returns whether one was under way.
    def cancel : Bool
      was = @dragging
      @held = @dragging = false
      @over = nil
      was
    end

    # Returns how many columns and rows the pointer is from where the button went down.
    def delta : {Int32, Int32}
      {@position[0] - @origin[0], @position[1] - @origin[1]}
    end

    private def move(msg : MouseMsg, target : T?) : Result
      return Result::Ignored unless @held
      # The release got lost, for example outside the window.
      return cancel ? Result::Cancelled : Result::Ignored unless msg.button.left?
      position = {msg.x, msg.y}
      return Result::Ignored if position == @position
      @position = position
      @over = target
      return Result::Moved if @dragging
      @dragging = true
      Result::Started
    end

    private def release(msg : MouseMsg, target : T?) : Result
      return Result::Ignored unless cancel
      @position = {msg.x, msg.y}
      @over = target
      Result::Dropped
    end
  end
end

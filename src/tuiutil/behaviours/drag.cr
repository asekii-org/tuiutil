module TUIUtil
  # Follows a target dragged with the left button, and drags from other windows.
  #
  # The program must be started with `drag: true` for the former and `drops: true` for the latter. A press alone is no
  # drag, so `Press` can handle the same events.
  #
  # ```
  # case @drag.handle(msg, @regions.at(msg))
  # when .started?, .moved? then highlight(@drag.over)
  # when .dropped?          then @drag.offer ? read_drop : reorder(@drag.source, @drag.over)
  # end
  # ```
  class Drag(T)
    enum Result
      # The event does not concern a drag.
      Ignored
      # The pointer left the cell where the button went down, or a drag from another window came in.
      Started
      # The pointer moved on to another cell, or what is dragged or under it changed.
      Moved
      # The button was released.
      Dropped
      # The drag ended without a drop.
      Cancelled
    end

    # The target the button went down on, nil for a drag from another window; it stays readable after the drop.
    getter source : T? = nil
    # The target under the pointer during a drag, nil over none; it stays readable after the drop.
    getter over : T? = nil
    # The latest event of a drag that came through the terminal, with its types and actions, nil for one with the
    # mouse; it stays readable after the drop.
    getter offer : DragMsg? = nil
    # The column and row where the drag began.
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

    # :ditto:
    def handle(msg : DragMsg, target : T?) : Result
      if msg.left?
        return @offer && cancel ? Result::Cancelled : Result::Ignored
      end
      position = {msg.x, msg.y}
      last = @offer if @dragging
      changed = position != @position || target != @over || last.nil? ||
                last.mimes != msg.mimes || last.actions != msg.actions
      unless last
        @source = nil unless msg.own?
        @origin = position unless msg.own?
      end
      @held = false
      @offer = msg
      @over = target
      @position = position
      @dragging = !msg.dropped?
      return Result::Dropped if msg.dropped?
      return Result::Started unless last
      changed ? Result::Moved : Result::Ignored
    end

    # Notes *target* as the `#source` of a drag to hand over with `DragDrop.start_cmd`. A drag with the mouse ends,
    # since the terminal takes over.
    def handle(msg : DragGestureMsg, target : T?) : Result
      cancelled = cancel
      @source = target
      @origin = @position = {msg.x, msg.y}
      cancelled ? Result::Cancelled : Result::Ignored
    end

    # Ends the drag without a drop and returns whether one was under way.
    def cancel : Bool
      was = @dragging
      @held = @dragging = false
      @over = nil
      @offer = nil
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
      # A drag that came through the terminal ends with its own message.
      return Result::Ignored unless @held && cancel
      @position = {msg.x, msg.y}
      @over = target
      Result::Dropped
    end
  end
end

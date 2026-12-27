module TUIUtil
  # Tracks the target under a pointer that moves with no button held.
  #
  # The program must be started with `hover: true`.
  class Hover(T)
    enum Result
      # The pointer is still over the same target, or did not move freely.
      Ignored
      # The pointer came onto another target.
      Entered
      # The pointer went off every target.
      Left
    end

    # The target under the pointer, or nil.
    getter target : T? = nil

    # Updates the target for *msg*; *target* is what is under the pointer, or nil.
    def handle(msg : MouseMsg, target : T?) : Result
      return Result::Ignored unless msg.motion? && msg.button.none?
      return Result::Ignored if target == @target
      @target = target
      target.nil? ? Result::Left : Result::Entered
    end

    # Forgets the target, as when the component is hidden.
    def clear : Nil
      @target = nil
    end
  end
end

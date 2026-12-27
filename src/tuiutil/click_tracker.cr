module TUIUtil
  # Pairs the press and release of the left button into clicks, which count on release.
  class ClickTracker
    # Counting on the press would close a prompt before the release report is read, leaving it to the shell.
    @pressed : Int32? = nil

    # Returns true when *msg* releases the left button on the *target* where it was pressed.
    #
    # *target* numbers what is under the pointer, by default its row; nil is nothing to click.
    def click?(msg : MouseMsg, target : Int32? = msg.y) : Bool
      return false if msg.motion?
      pressed, @pressed = @pressed, nil
      return !pressed.nil? && pressed == target if msg.release?
      @pressed = target if msg.button.left?
      false
    end
  end
end

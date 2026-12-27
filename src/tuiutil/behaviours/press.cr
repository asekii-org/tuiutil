module TUIUtil
  # Turns presses and releases of the left button into clicks on a target.
  #
  # A click counts on release, over the target where the button went down.
  #
  # ```
  # press = TUIUtil::Press(Int32).new
  # save if press.handle(msg, regions.at(msg)).clicked?
  # ```
  class Press(T)
    enum Result
      # The event does not concern a press.
      Ignored
      # The button went down on a target.
      Pressed
      # The button was released on the target it went down on.
      Clicked
      # The press ended without a click.
      Cancelled
    end

    # The target the button is held on, or nil.
    getter pressed : T? = nil
    # How often the current target was pressed in quick succession, from 1 to 3; 0 before the first press.
    getter count : Int32 = 0

    @counter = ClickCounter.new

    # Updates the press for *msg*; *target* is what is under the pointer, nil for nothing to click.
    def handle(msg : MouseMsg, target : T?) : Result
      return Result::Ignored if msg.motion?
      # Counting on the press would close a prompt before the release report is read, leaving it to the shell.
      held, @pressed = @pressed, nil
      if !msg.release? && msg.button.left? && !target.nil?
        @pressed = target
        @count = @counter.press(msg.x, msg.y)
        return Result::Pressed
      end
      return Result::Ignored if held.nil?
      msg.release? && held == target ? Result::Clicked : Result::Cancelled
    end
  end
end

module TUIUtil
  # Counts presses that follow each other quickly in one place, to tell single, double and triple clicks apart.
  class ClickCounter
    # How close in time presses must come to count as a double or triple click.
    INTERVAL = 400.milliseconds

    @last : {Int32, Int32, Time::Instant}? = nil
    @count = 0

    # Records a press at *x* and *y* and returns 1, 2 or 3 for a single, double or triple click; a fourth press
    # starts over at 1.
    def press(x : Int32, y : Int32) : Int32
      now = Time.instant
      last = @last
      repeated = last && last[0] == x && last[1] == y && now - last[2] < INTERVAL
      @last = {x, y, now}
      @count = repeated ? @count % 3 + 1 : 1
    end
  end
end

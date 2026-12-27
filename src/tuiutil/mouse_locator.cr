module TUIUtil
  # Turns the screen rows of mouse events into lines of the view, asking the terminal where the frame is when the
  # renderer does not know. Events that arrive meanwhile are held until the answer.
  # :nodoc:
  class MouseLocator
    # How long the terminal has to answer.
    PATIENCE = 200.milliseconds

    # Whether an answer is outstanding.
    getter? asking : Bool = false
    # The number of the latest question, for `#give_up`.
    getter question : Int32 = 0

    @held = [] of MouseMsg

    def initialize(@renderer : Renderer)
    end

    # Returns *msg* in the view's coordinates, or nil when it is held. The block runs when a question was asked.
    def locate(msg : MouseMsg, & : ->) : MouseMsg?
      unless @asking
        @renderer.view_row(msg.y).try { |line| return msg.at(msg.x, line) }
      end
      @held << msg
      return nil if @asking
      @asking = true
      @question += 1
      @renderer.ask_position
      yield
      nil
    end

    # Takes the cursor's screen *row* and returns the held events in the view's coordinates.
    def answer(row : Int32) : Array(MouseMsg)
      @renderer.cursor_at(row)
      held = @held
      reset
      held.compact_map { |msg| @renderer.view_row(msg.y).try { |line| msg.at(msg.x, line) } }
    end

    # Drops the held events if *question* is still unanswered, and returns whether it was.
    def give_up(question : Int32) : Bool
      return false unless @asking && question == @question
      reset
      true
    end

    # Drops the held events and the outstanding question.
    def reset : Nil
      @asking = false
      @held = [] of MouseMsg
    end
  end
end

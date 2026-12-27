module TUIUtil
  # Keeps scrolling while a drag is held past the top or bottom of a view.
  #
  # ```
  # edge = TUIUtil::EdgeScroll.new
  # cmd = edge.drag(msg, height) # on every motion with the button held
  # cmd = edge.update(msg) { |rows| scroll.by(rows) }
  # edge.stop # on release
  # ```
  class EdgeScroll
    # Scrolls the view of one `EdgeScroll` a step further.
    class TickMsg < Msg
      # :nodoc:
      getter owner : UInt64
      # :nodoc:
      getter tag : Int32

      # :nodoc:
      def initialize(@owner : UInt64, @tag : Int32)
      end
    end

    # Rows scrolled at once, however far away the pointer is.
    MAX_ROWS = 5

    # Rows inside the view that count as its edge. A view that touches the edge
    # of the screen needs at least 1, since the pointer can't go past it.
    property margin : Int32
    property interval : Time::Span

    # Pointer position of the last drag event.
    getter x = 0
    # :ditto:
    getter y = 0

    @rows = 0
    @tag = 0

    def initialize(*, @margin : Int32 = 0, @interval : Time::Span = 50.milliseconds)
    end

    # Notes the pointer in a view of *height* rows and starts scrolling when it
    # is past an edge.
    def drag(msg : MouseMsg, height : Int32) : Cmd?
      @x, @y = msg.x, msg.y
      running = active?
      @rows = rows_for(msg.y, height)
      return stop unless active?
      tick unless running
    end

    # Yields the rows to scroll, negative for up, when *msg* is its own tick.
    # Returns the command for the next one.
    def update(msg : Msg, & : Int32 ->) : Cmd?
      return unless msg.is_a?(TickMsg) && msg.owner == object_id && msg.tag == @tag
      return unless active?
      yield @rows
      tick if active?
    end

    # Stops scrolling.
    def stop : Nil
      @rows = 0
      @tag += 1
    end

    def active? : Bool
      @rows != 0
    end

    private def rows_for(y : Int32, height : Int32) : Int32
      if y < @margin
        -Math.min(@margin - y, MAX_ROWS)
      elsif y >= height - @margin
        Math.min(y - (height - @margin) + 1, MAX_ROWS)
      else
        0
      end
    end

    private def tick : Cmd
      @tag += 1
      owner, tag = object_id, @tag
      TUIUtil.tick(@interval) { TickMsg.new(owner, tag).as(Msg?) }
    end
  end
end

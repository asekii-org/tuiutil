module TUIUtil
  # Tracks whether a text cursor shows, for a cursor drawn by the caller.
  #
  # ```
  # blink = TUIUtil::Blink.new
  # cmd = blink.focus
  # cmd = blink.update(msg)
  # draw_cursor if blink.visible?
  # ```
  class Blink
    # How the cursor shows while focused.
    enum Mode
      # Switches between shown and hidden.
      Blink
      # Always shown.
      Static
      # Never shown.
      Hide

      # Returns the mode called *name*, or `Blink` for an unknown name.
      def self.named(name : String) : self
        parse?(name) || Blink
      end
    end

    # Switches the cursor of one `Blink`.
    class TickMsg < Msg
      # :nodoc:
      getter owner : UInt64
      # :nodoc:
      getter tag : Int32

      # :nodoc:
      def initialize(@owner : UInt64, @tag : Int32)
      end
    end

    getter mode : Mode
    getter? focused = false
    getter? visible = false
    property speed : Time::Span

    @tag = 0

    def initialize(@mode : Mode = Mode::Blink, *, @speed : Time::Span = 530.milliseconds)
    end

    # Shows the cursor and returns the command that keeps it blinking.
    def focus : Cmd?
      @focused = true
      @visible = !@mode.hide?
      tick
    end

    # Hides the cursor.
    def blur : Nil
      @focused = false
      @visible = false
      @tag += 1
    end

    # Changes the mode. Blinking starts with the next `#focus` or `#reset`.
    def mode=(mode : Mode) : Mode
      @mode = mode
      @visible = @focused && !mode.hide?
      @tag += 1
      mode
    end

    # Shows the cursor for a full period, as after a key press.
    def reset : Cmd?
      return unless @focused && @mode.blink?
      @visible = true
      tick
    end

    # Handles a `TickMsg` of its own and ignores every other message.
    def update(msg : Msg) : Cmd?
      return unless msg.is_a?(TickMsg) && msg.owner == object_id && msg.tag == @tag
      return unless @focused && @mode.blink?
      @visible = !@visible
      tick
    end

    private def tick : Cmd?
      return unless @mode.blink?
      @tag += 1
      owner, tag = object_id, @tag
      TUIUtil.tick(@speed) { TickMsg.new(owner, tag).as(Msg?) }
    end
  end
end

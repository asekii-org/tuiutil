require "uri"

module TUIUtil
  # What becomes of dragged things where they land.
  @[Flags]
  enum DragAction
    Copy = 1
    Move = 2
  end

  # A drag from the desktop over the view, sent when the program takes drops.
  #
  # The desktop refuses the drop until the model answers with
  # `DragDrop.accept_cmd`.
  class DragMsg < PointerMsg
    enum Kind
      Moved
      Left
      Dropped
    end

    getter kind : Kind
    getter x : Int32
    getter y : Int32
    # The MIME types on offer.
    getter mimes : Array(String)
    # What the source allows.
    getter actions : DragAction
    # Whether the drag was started by this program, with `DragDrop.start_cmd`.
    getter? own : Bool

    delegate moved?, left?, dropped?, to: @kind

    def initialize(@kind : Kind, @x : Int32, @y : Int32, @mimes = [] of String,
                   @actions = DragAction::Copy, *, @own = false)
    end

    # Returns whether the source offers *mime*.
    def offers?(mime : String) : Bool
      @mimes.includes?(mime)
    end

    # Returns the same event at another cell.
    def at(x : Int32, y : Int32) : DragMsg
      DragMsg.new(@kind, x, y, @mimes, @actions, own: @own)
    end
  end

  # The user began to drag at a cell, sent when the program offers drags.
  #
  # Answer with `DragDrop.start_cmd` to hand things to the desktop. The terminal
  # refuses a drag that does not follow such a gesture.
  class DragGestureMsg < PointerMsg
    getter x : Int32
    getter y : Int32

    def initialize(@x : Int32, @y : Int32)
    end

    # Returns the same event at another cell.
    def at(x : Int32, y : Int32) : DragGestureMsg
      DragGestureMsg.new(x, y)
    end
  end

  # Carries dropped data asked for with `DragDrop.read_cmd`.
  class DropDataMsg < Msg
    getter mime : String
    getter data : Bytes
    # The POSIX name of what went wrong, such as `EIO`, or `nil`.
    getter error : String?

    def initialize(@mime : String, @data : Bytes = Bytes.empty, @error : String? = nil)
    end

    # Returns the data as text.
    def text : String
      String.new(@data).scrub
    end

    # Returns the local paths in a `text/uri-list`.
    def paths : Array(String)
      text.each_line.compact_map do |line|
        next unless rest = line.strip.lchop?("file://")
        path = rest.lchop("localhost")
        URI.decode(path) if path.starts_with?('/')
      end.to_a
    end
  end

  # A drag started with `DragDrop.start_cmd` is over.
  class DragEndMsg < Msg
    # What the target did, or `nil` when nothing was dropped. Delete moved
    # things only when this is `DragAction::Move`.
    getter action : DragAction?
    # The POSIX name of what kept the drag from starting, such as `EPERM`, or `nil`.
    getter error : String?

    def initialize(@action : DragAction? = nil, @error : String? = nil)
    end
  end
end

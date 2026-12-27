module TUIUtil
  # An event delivered to `Model#update`.
  abstract class Msg
  end

  # Marks messages that ask something of the program; the model never gets them.
  # :nodoc:
  module HostRequest
  end

  # A key the user pressed.
  class KeyMsg < Msg
    getter key : Key
    # Whether the key was held down until it came again. Without `key_events: true` repeats look like presses.
    getter? repeat : Bool
    # Whether a `KeyReleaseMsg` will tell when the key is let go. It never does without `key_events: true`, or in a
    # terminal that does not report releases.
    getter? release_follows : Bool

    def initialize(@key : Key, *, @repeat = false, @release_follows = false)
    end

    def to_s(io : IO) : Nil
      @key.to_s(io)
    end
  end

  # A key the user let go, sent to programs with `key_events: true`.
  class KeyReleaseMsg < Msg
    # The key as its `KeyMsg` had it, also when a modifier was let go first.
    getter key : Key

    def initialize(@key : Key)
    end

    def to_s(io : IO) : Nil
      @key.to_s(io)
    end
  end

  # A modifier key pressed or let go by itself, sent to programs with `key_events: true`.
  class ModifierMsg < Msg
    enum Modifier
      Ctrl
      Alt
      Super
      Shift
    end

    getter modifier : Modifier
    getter? release : Bool
    # Whether it is the key on the right side.
    getter? right : Bool

    def initialize(@modifier : Modifier, *, @release = false, @right = false)
    end
  end

  # Text pasted with bracketed paste.
  class PasteMsg < Msg
    getter text : String

    def initialize(@text : String)
    end
  end

  # An event at a cell counted from 0: `MouseMsg`, `DragMsg` or `DragGestureMsg`.
  abstract class PointerMsg < Msg
    abstract def x : Int32
    abstract def y : Int32

    # Returns the same event at another cell.
    abstract def at(x : Int32, y : Int32) : PointerMsg
  end

  # A mouse button press or release, a wheel turn, or a move, at a cell counted from 0; sent when the program
  # tracks the mouse.
  class MouseMsg < PointerMsg
    enum Button
      None
      Left
      Middle
      Right
      WheelUp
      WheelDown
      WheelLeft
      WheelRight
    end

    getter button : Button
    getter x : Int32
    getter y : Int32
    getter? release : Bool
    getter? shift : Bool
    getter? alt : Bool
    getter? ctrl : Bool
    # Whether the pointer moved, with `#button` held if the program tracks drags, or with none if it tracks hovering.
    getter? motion : Bool

    def initialize(@button : Button, @x : Int32, @y : Int32, *, @release = false, @shift = false, @alt = false,
                   @ctrl = false, @motion = false)
    end

    # Returns whether the wheel turned.
    def wheel? : Bool
      button.wheel_up? || button.wheel_down? || button.wheel_left? || button.wheel_right?
    end

    # Returns the direction the wheel turned as columns and lines, each -1, 0 or 1. Shift turns it sideways.
    def wheel_steps : {Int32, Int32}
      case button
      when .wheel_up?    then shift? ? {-1, 0} : {0, -1}
      when .wheel_down?  then shift? ? {1, 0} : {0, 1}
      when .wheel_left?  then {-1, 0}
      when .wheel_right? then {1, 0}
      else                    {0, 0}
      end
    end

    # Returns the lines the wheel turned, -1, 0 or 1, whether or not shift is held.
    def wheel_lines : Int32
      button.wheel_up? ? -1 : button.wheel_down? ? 1 : 0
    end

    # Returns whether a button went down.
    def press? : Bool
      !release? && !motion? && !wheel? && !button.none?
    end

    # Returns the same event at column *x* and row *y*.
    def at(x : Int32, y : Int32) : MouseMsg
      MouseMsg.new(button, x, y, release: release?, shift: shift?, alt: alt?, ctrl: ctrl?, motion: motion?)
    end
  end

  # The terminal's size, sent at start and on every resize.
  class ResizeMsg < Msg
    getter width : Int32
    getter height : Int32

    def initialize(@width : Int32, @height : Int32)
    end
  end

  # The terminal gained or lost focus; sent when the program asks for it.
  class FocusMsg < Msg
    getter? focused : Bool

    def initialize(@focused : Bool)
    end
  end

  # Asks the program to print text above its inline frame; see `TUIUtil.print_above`.
  # :nodoc:
  class PrintMsg < Msg
    include HostRequest

    getter text : String

    def initialize(@text : String)
    end
  end

  # Asks the program to change screens; see `TUIUtil.alt_screen`.
  # :nodoc:
  class ScreenMsg < Msg
    include HostRequest

    getter? alt : Bool

    def initialize(@alt : Bool)
    end
  end

  # Asks the program to stop until the shell continues it; see `SUSPEND`.
  # :nodoc:
  class SuspendMsg < Msg
    include HostRequest
  end

  # The screen row of the cursor, in answer to a query.
  # :nodoc:
  class CursorMsg < Msg
    getter row : Int32

    def initialize(@row : Int32)
    end
  end

  # Tells that the terminal had its time to answer cursor query *question*.
  # :nodoc:
  class CursorLateMsg < Msg
    getter question : Int32

    def initialize(@question : Int32)
    end
  end

  # :nodoc:
  class QuitMsg < Msg
  end

  # :nodoc:
  class InterruptMsg < Msg
  end

  # :nodoc:
  class TimeoutMsg < Msg
  end

  # Carries the exception of a failed command to the loop.
  # :nodoc:
  class FailureMsg < Msg
    getter error : Exception

    def initialize(@error : Exception)
    end
  end

  # Asks the program to hand the terminal to *argv* and to send `#callback`'s message when it exits.
  #
  # *callback* receives whether the process exited successfully.
  class ExecMsg < Msg
    include HostRequest

    getter argv : Array(String)
    getter callback : Proc(Bool, Msg?)

    def initialize(@argv : Array(String), &@callback : Bool -> Msg?)
    end
  end
end

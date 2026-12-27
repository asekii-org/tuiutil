module TUIUtil
  # An interactive component: state updated by messages and drawn as text.
  abstract class Model
    # Returns the command to run at start.
    def init : Cmd?
      nil
    end

    # Updates the state for *msg* and returns a command to run, if any.
    abstract def update(msg : Msg) : Cmd?

    # Returns the current frame. A program calls it once for messages that arrive together, not after each one.
    abstract def view : String

    # Tells the model whether it gets the keys; a `Panes` calls it when focus moves.
    def focused=(value : Bool) : Nil
    end

    # Returns the shape of the mouse pointer over the cell *x*, *y* of the view.
    def pointer_shape(x : Int32, y : Int32) : VTUtil::PointerShape
      VTUtil::PointerShape::Default
    end

    # Returns the text cursor to show on the view, or nil to hide it.
    def text_cursor : TextCursor?
    end
  end
end

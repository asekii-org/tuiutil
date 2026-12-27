module TUIUtil
  # Pairs the press and release of the left button into clicks, which count on release.
  #
  # `Press` tells more about a click and takes targets of any type.
  class ClickTracker
    @press = Press(Int32).new

    # Returns true when *msg* releases the left button on the *target* where it was pressed.
    #
    # *target* numbers what is under the pointer, by default its row; nil is nothing to click.
    def click?(msg : MouseMsg, target : Int32? = msg.y) : Bool
      @press.handle(msg, target).clicked?
    end
  end
end

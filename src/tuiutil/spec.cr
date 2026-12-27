require "vtutil/vt"
require "../tuiutil"

module TUIUtil
  # Runs a model without a terminal, for specs: send it input and read the screen.
  #
  # Messages reach the model as they do from a `Program`, and its commands run. The screen is what a terminal of the
  # given size shows.
  #
  # ```
  # require "tuiutil/spec"
  #
  # test = TUIUtil::Test.new(Picker.new(["one", "two"]))
  # test.press("down")
  # test.screen.should eq "  one\n> two"
  # test.press("q")
  # test.quit?.should be_true
  # ```
  class Test
    # Raised when the screen does not show what a spec waits for or clicks on.
    class Failure < Exception
    end

    private enum Ending
      Quit
      Interrupted
    end

    getter model : Model
    getter width : Int32
    getter height : Int32
    # What the model asked of its program, such as to print, suspend or change the title. Nothing carries it out.
    getter requests = [] of Msg

    @channel = Channel(Msg).new(64)
    @parser = InputParser.new
    @ending : Ending? = nil
    @view = ""
    # The screen the view is shown on, nil until someone looks.
    @terminal : VTUtil::Terminal? = nil

    # Starts *model* on a screen of *width* x *height* cells.
    #
    # A view that is too high loses lines at the top, or at the bottom with *alt_screen*. *key_map* renames keys, as it
    # does in a `Program`.
    def initialize(@model : Model, @width : Int32 = 80, @height : Int32 = 24, *, @alt_screen : Bool = false,
                   key_map : KeyMap? = nil)
      @model = key_map.wrap(@model) if key_map
      execute(@model.init)
      draw
      send(ResizeMsg.new(@width, @height))
    end

    # Returns whether the model quit. It gets no messages after that.
    def quit? : Bool
      @ending == Ending::Quit
    end

    # Returns whether the model aborted with `INTERRUPT`. It gets no messages after that.
    def interrupted? : Bool
      @ending == Ending::Interrupted
    end

    # Sends *msg* to the model, then the messages of commands that are done at once.
    #
    # Raises what a command raises.
    def send(msg : Msg) : Nil
      deliver(msg)
      settle
    end

    # Presses keys, named as in `Keys#bind`; spaces separate the keys of a sequence.
    #
    # Raises `ArgumentError` for an unknown key.
    #
    # ```
    # test.press("ctrl+s", "g g")
    # ```
    def press(*names : String) : Nil
      parse(names).each { |key| send(KeyMsg.new(key)) }
    end

    # Presses keys, named as in `#press`, and keeps them down, as in a program with `key_events: true`. Each then
    # repeats *repeats* times.
    #
    # ```
    # test.hold("space")
    # test.release("space")
    # ```
    def hold(*names : String, repeats : Int32 = 0) : Nil
      parse(names).each do |key|
        send(KeyMsg.new(key, release_follows: true))
        repeats.times { send(KeyMsg.new(key, repeat: true, release_follows: true)) }
      end
    end

    # Lets go of keys that `#hold` pressed.
    def release(*names : String) : Nil
      parse(names).each { |key| send(KeyReleaseMsg.new(key)) }
    end

    # Types *text* character by character; a newline is the enter key and a tab the tab key.
    def type(text : String) : Nil
      text.each_char do |char|
        key = case char
              when '\n' then Key.new("enter")
              when '\t' then Key.new("tab")
              else           Key.char(char)
              end
        send(KeyMsg.new(key))
      end
    end

    # Pastes *text* at once.
    def paste(text : String) : Nil
      send(PasteMsg.new(text))
    end

    # Sends *bytes* as the terminal would, escape sequences included.
    def feed(bytes : String | Bytes) : Nil
      @parser.feed(bytes.to_slice).each { |msg| send(msg) }
    end

    # Changes the size of the screen.
    def resize(@width : Int32, @height : Int32) : Nil
      send(ResizeMsg.new(@width, @height))
    end

    # Tells the model that the terminal gained or lost focus.
    def focus(focused : Bool = true) : Nil
      send(FocusMsg.new(focused))
    end

    # Clicks *count* times on a cell of the screen.
    def click(x : Int32, y : Int32, button : MouseMsg::Button = MouseMsg::Button::Left, *, count : Int32 = 1,
              shift : Bool = false, alt : Bool = false, ctrl : Bool = false) : Nil
      count.times do
        mouse(button, x, y, shift: shift, alt: alt, ctrl: ctrl)
        mouse(button, x, y, shift: shift, alt: alt, ctrl: ctrl, release: true)
      end
    end

    # Clicks on the first cell of *text*, as `#find` finds it.
    #
    # Raises `Failure` when the screen does not show it.
    def click(text : String, button : MouseMsg::Button = MouseMsg::Button::Left, **options) : Nil
      x, y = find(text) || fail("no #{text.inspect} on the screen")
      click(x, y, button, **options)
    end

    # Moves the pointer to a cell of the screen, with no button held unless *button* is given.
    def move(x : Int32, y : Int32, button : MouseMsg::Button = MouseMsg::Button::None) : Nil
      mouse(button, x, y, motion: true)
    end

    # Presses at the cell *from*, moves to the cell *to* and releases there.
    def drag(from : {Int32, Int32}, to : {Int32, Int32}, button : MouseMsg::Button = MouseMsg::Button::Left) : Nil
      mouse(button, *from)
      move(*to, button)
      mouse(button, *to, release: true)
    end

    # Turns the wheel by *notches* over a cell, down when positive.
    def wheel(notches : Int32, x : Int32 = 0, y : Int32 = 0, *, shift : Bool = false) : Nil
      button = notches < 0 ? MouseMsg::Button::WheelUp : MouseMsg::Button::WheelDown
      notches.abs.times { mouse(button, x, y, shift: shift) }
    end

    # Returns the rows of the screen as plain text, without blanks at their ends and without the empty rows at the
    # bottom.
    def lines : Array(String)
      rows = (0...@height).map { |y| terminal.row_text(y) }
      while rows.last?.try(&.empty?)
        rows.pop
      end
      rows
    end

    # Returns `#lines` joined by newlines.
    def screen : String
      lines.join('\n')
    end

    # Returns a cell of the screen, with its colors and attributes.
    def cell(x : Int32, y : Int32) : VTUtil::Cell
      terminal.cell(x, y)
    end

    # Returns the column and row where *text* first shows within a row, or nil.
    def find(text : String) : {Int32, Int32}?
      lines.each_with_index do |line, y|
        line.index(text).try { |at| return {Ansi.width(line[0, at]), y} }
      end
      nil
    end

    # Returns the column and row of the text cursor, or nil when none shows.
    def cursor : {Int32, Int32}?
      return unless cursor = @model.text_cursor
      y = cursor.y - dropped
      {cursor.x, y} if 0 <= cursor.x < @width && 0 <= y < @height
    end

    # Lets commands run until the screen shows *text*.
    #
    # Raises `Failure` when it does not within *timeout*.
    def wait_for(text : String | Regex, timeout : Time::Span = 2.seconds) : Nil
      wait_until(timeout, "no #{text.inspect} on the screen") { shows?(text) }
    end

    # Lets commands run until the screen no longer shows *text*.
    #
    # Raises `Failure` when it still does after *timeout*.
    def wait_without(text : String | Regex, timeout : Time::Span = 2.seconds) : Nil
      wait_until(timeout, "still #{text.inspect} on the screen") { !shows?(text) }
    end

    # Lets commands run until the block returns true.
    #
    # Raises `Failure` with *message* when it does not within *timeout*.
    def wait_until(timeout : Time::Span = 2.seconds, message : String = "waited in vain", & : -> Bool) : Nil
      deadline = Time.instant + timeout
      until yield
        left = deadline - Time.instant
        fail(message) if @ending || left <= Time::Span.zero
        select
        when msg = @channel.receive
          send(msg)
        when timeout(left)
        end
      end
    end

    private def parse(names : Enumerable(String)) : Array(Key)
      names.to_a.flat_map(&.split).map do |name|
        Key.parse(name) || raise ArgumentError.new("unknown key #{name.inspect}")
      end
    end

    private def shows?(text : String | Regex) : Bool
      case text
      in String then screen.includes?(text)
      in Regex  then screen.matches?(text)
      end
    end

    private def fail(message : String) : NoReturn
      raise Failure.new("#{message}:\n#{screen}")
    end

    # Pointer events reach a model in the coordinates of its view.
    private def mouse(button : MouseMsg::Button, x : Int32, y : Int32, **options) : Nil
      send(MouseMsg.new(button, x, y + dropped, **options))
    end

    # The lines of the view that are lost above the screen.
    private def dropped : Int32
      @alt_screen ? 0 : Math.max(@view.count('\n') + 1 - @height, 0)
    end

    private def terminal : VTUtil::Terminal
      @terminal ||= VTUtil::Terminal.new(@width, @height).tap do |terminal|
        lines = @view.split('\n')[dropped..].first(@height)
        VTUtil::Emulator.new(terminal).feed(lines.join("\r\n") { |line| Ansi.truncate(line, @width) })
      end
    end

    # Draws after each message, as a program does for input that comes one by one.
    private def draw : Nil
      @view = @model.view
      @terminal = nil
    end

    private def deliver(msg : Msg) : Nil
      return if @ending
      case msg
      when QuitMsg      then finish(:quit)
      when InterruptMsg then finish(:interrupted)
      when FailureMsg   then raise msg.error
      when BatchMsg     then msg.cmds.each { |cmd| execute(cmd) }
      when HostRequest  then @requests << msg
      else
        execute(@model.update(msg))
        draw unless @ending
      end
    end

    private def finish(ending : Ending) : Nil
      @ending = ending
      draw
    end

    private def execute(cmd : Cmd?) : Nil
      return unless cmd
      return finish(:quit) if cmd == QUIT
      return finish(:interrupted) if cmd == INTERRUPT
      spawn do
        msg = begin
          cmd.call
        rescue error
          FailureMsg.new(error)
        end
        @channel.send(msg) if msg
      end
    end

    # Delivers the messages of commands that need no waiting, and those of the commands that follow from them.
    private def settle : Nil
      idle = 0
      until idle == 2 || @ending
        Fiber.yield
        select
        when msg = @channel.receive
          deliver(msg)
          idle = 0
        else
          idle += 1
        end
      end
    end
  end
end

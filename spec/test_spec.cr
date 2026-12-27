require "./spec_helper"

private class Loaded < TUIUtil::Msg
end

# A list that picks with the keys or the mouse, and shows what it was told.
private class Picker < TUIUtil::Model
  getter seen = [] of String
  @cursor = 0
  @note = "-"

  def initialize(@items : Array(String))
    @keys = TUIUtil::Keys(Symbol).new
    @keys.bind(:top, "g g")
    @keys.bind(:down, "down", "j")
    @keys.bind(:quit, "q")
  end

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    case msg
    when TUIUtil::PasteMsg  then @note = msg.text
    when TUIUtil::FocusMsg  then @note = "focus #{msg.focused?}"
    when TUIUtil::ResizeMsg then @seen << "#{msg.width}x#{msg.height}"
    when TUIUtil::MouseMsg
      @seen << "#{msg.button} #{msg.x} #{msg.y}#{" up" if msg.release?}#{" move" if msg.motion?}"
      @cursor = msg.y if msg.press?
    when Loaded then @note = "loaded"
    when TUIUtil::KeyMsg
      return command(msg.to_s) unless action = @keys.handle(msg)
      case action
      when :top  then @cursor = 0
      when :down then @cursor += 1
      when :quit then return TUIUtil::QUIT
      end
    end
    nil
  end

  private def command(key : String) : TUIUtil::Cmd?
    case key
    when "l" then TUIUtil.tick(20.milliseconds) { Loaded.new }
    when "n" then -> { Loaded.new.as(TUIUtil::Msg?) }
    when "b" then TUIUtil.batch(TUIUtil.print_above("up"), TUIUtil.window_title("t"))
    when "x" then -> : TUIUtil::Msg? { raise "command failed" }
    when "i" then TUIUtil::INTERRUPT
    when "d" then TUIUtil.batch(TUIUtil::QUIT, TUIUtil.print_above("late"))
    end
  end

  def view : String
    rows = @items.map_with_index { |item, row| "#{row == @cursor ? '>' : ' '} \e[31m#{item}\e[m   " }
    (rows << @note).join('\n')
  end

  def text_cursor : TUIUtil::TextCursor?
    TUIUtil::TextCursor.new(0, @cursor)
  end
end

private def picker(width = 20, height = 5, **options) : {TUIUtil::Test, Picker}
  model = Picker.new(["one", "日本 two", "three"])
  {TUIUtil::Test.new(model, width, height, **options), model}
end

describe TUIUtil::Test do
  it "shows the view as plain text" do
    test, model = picker
    test.screen.should eq "> one\n  日本 two\n  three\n-"
    test.lines.size.should eq 4
    model.seen.should eq ["20x5"]
  end

  it "presses keys and sequences by name" do
    test, _ = picker
    test.press("down", "j")
    test.lines[2].should eq "> three"
    test.press("g g")
    test.lines[0].should eq "> one"
    expect_raises(ArgumentError, %(unknown key "nope")) { test.press("nope") }
  end

  it "types, pastes and feeds bytes" do
    test, _ = picker
    test.type("jj")
    test.cursor.should eq({0, 2})
    test.paste("pasted")
    test.lines.last.should eq "pasted"
    test.feed("\e[O")
    test.lines.last.should eq "focus false"
    test.focus
    test.lines.last.should eq "focus true"
  end

  it "finds text and clicks on it, wide characters included" do
    test, model = picker
    test.find("two").should eq({7, 1})
    test.find("four").should be_nil
    test.click("two")
    model.seen.last(2).should eq ["Left 7 1", "Left 7 1 up"]
    test.lines[1].should start_with ">"
    expect_raises(TUIUtil::Test::Failure, /no "four" on the screen:\n  one/) { test.click("four") }
  end

  it "drags and turns the wheel" do
    test, model = picker
    test.drag({1, 0}, {2, 2})
    test.wheel(-1, 3, 1)
    model.seen.last(4).should eq ["Left 1 0", "Left 2 2 move", "Left 2 2 up", "WheelUp 3 1"]
  end

  it "keeps the colors of cells" do
    test, _ = picker
    test.cell(2, 0).fg.should_not eq test.cell(0, 0).fg
  end

  it "cuts a view that is too large, as the renderer does" do
    test, model = picker(6, 2)
    test.screen.should eq "  thre\n-"
    test.cursor.should be_nil
    test.click(0, 0)
    model.seen.should contain "Left 0 2"
    test.cursor.should eq({0, 0})

    test, _ = picker(6, 2, alt_screen: true)
    test.screen.should eq "> one\n  日本"
    test.resize(20, 5)
    test.lines.size.should eq 4
  end

  it "runs commands" do
    test, _ = picker
    test.press("n")
    test.lines.last.should eq "loaded"
  end

  it "waits for commands that take a while" do
    test, _ = picker
    test.press("l")
    test.lines.last.should eq "-"
    test.wait_for("loaded")
    test.wait_without("-")
    expect_raises(TUIUtil::Test::Failure, "no \"nope\" on the screen") { test.wait_for("nope", 5.milliseconds) }
  end

  it "raises what a command raises" do
    test, _ = picker
    expect_raises(Exception, "command failed") { test.press("x") }
  end

  it "keeps requests to the program from the model" do
    test, _ = picker
    test.press("b")
    test.requests.map(&.class).should eq [TUIUtil::PrintMsg, TUIUtil::Status::Request]
  end

  it "sends nothing once the model ended" do
    test, model = picker
    test.press("q", "j")
    test.quit?.should be_true
    test.interrupted?.should be_false
    test.lines[0].should eq "> one"
    test.resize(9, 9)
    model.seen.should eq ["20x5"]

    test, _ = picker
    test.press("i")
    test.interrupted?.should be_true

    test, _ = picker
    test.press("d")
    test.quit?.should be_true
  end

  it "takes a key map" do
    test, _ = picker(key_map: TUIUtil::KeyMap.parse(["x=j j"]))
    test.press("x")
    test.cursor.should eq({0, 2})
  end
end

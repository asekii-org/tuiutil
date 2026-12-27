require "./spec_helper"

private alias Button = TUIUtil::MouseMsg::Button

private def down(x : Int32, y : Int32 = 0, button : Button = Button::Left, *, shift = false) : TUIUtil::MouseMsg
  TUIUtil::MouseMsg.new(button, x, y, shift: shift)
end

private def up(x : Int32, y : Int32 = 0) : TUIUtil::MouseMsg
  TUIUtil::MouseMsg.new(Button::Left, x, y, release: true)
end

private def held(x : Int32, y : Int32 = 0) : TUIUtil::MouseMsg
  TUIUtil::MouseMsg.new(Button::Left, x, y, motion: true)
end

private TEXT = "hello big world"

# Sends *msg* to *selection* over `TEXT`, where a cell is an offset.
private def send(selection : TUIUtil::TextSelection(Int32), msg : TUIUtil::MouseMsg)
  selection.handle(msg, msg.x) { |offset, unit| bounds(offset, unit) }
end

private def bounds(offset : Int32, unit : TUIUtil::TextSelection::Unit) : {Int32, Int32}
  return {0, TEXT.size} if unit.line?
  first = offset == 0 ? 0 : (TEXT.rindex(' ', offset - 1).try(&.+(1)) || 0)
  {first, TEXT.index(' ', offset) || TEXT.size}
end

describe TUIUtil::TextSelection do
  it "selects the text dragged over, in either direction" do
    selection = TUIUtil::TextSelection(Int32).new
    send(selection, down(4)).started?.should be_true
    send(selection, held(8)).extended?.should be_true
    selection.range.should eq({4, 8})
    send(selection, held(1))
    selection.range.should eq({1, 4})
    selection.head.should eq 1
    send(selection, up(1)).finished?.should be_true
    selection.dragging?.should be_false
  end

  it "reports a click that selects nothing" do
    selection = TUIUtil::TextSelection(Int32).new
    send(selection, down(4))
    send(selection, up(4)).clicked?.should be_true
    selection.empty?.should be_true
  end

  it "selects a word, then the line, on repeated clicks" do
    selection = TUIUtil::TextSelection(Int32).new
    send(selection, down(7))
    send(selection, up(7))
    send(selection, down(7))
    selection.range.should eq({6, 9})
    send(selection, up(7))
    send(selection, down(7))
    selection.range.should eq({0, 15})
  end

  it "keeps the first word selected while a drag adds whole words" do
    selection = TUIUtil::TextSelection(Int32).new
    send(selection, down(7))
    send(selection, up(7))
    send(selection, down(7))
    send(selection, held(12))
    selection.range.should eq({6, 15})
    send(selection, held(2))
    selection.range.should eq({0, 9})
  end

  it "extends from the last click with shift" do
    selection = TUIUtil::TextSelection(Int32).new
    send(selection, down(2))
    send(selection, up(2))
    send(selection, down(9, shift: true)).extended?.should be_true
    selection.range.should eq({2, 9})
  end

  it "ignores the wheel, other buttons and motion without a press" do
    selection = TUIUtil::TextSelection(Int32).new
    send(selection, down(2, button: Button::WheelUp)).ignored?.should be_true
    send(selection, down(2, button: Button::Right)).ignored?.should be_true
    send(selection, held(5)).ignored?.should be_true
    send(selection, up(5)).ignored?.should be_true
  end
end

describe TUIUtil::EdgeScroll do
  it "scrolls on every tick while the pointer is past an edge" do
    edge = TUIUtil::EdgeScroll.new(interval: 1.millisecond)
    edge.drag(held(0, 5), 10).should be_nil
    cmd = edge.drag(held(3, 11), 10)
    edge.active?.should be_true
    rows = [] of Int32
    2.times do
      msg = cmd.try(&.call) || fail "no tick"
      cmd = edge.update(msg) { |count| rows << count }
    end
    rows.should eq [2, 2]
    {edge.x, edge.y}.should eq({3, 11})
  end

  it "starts one chain of ticks however often the pointer moves" do
    edge = TUIUtil::EdgeScroll.new(interval: 1.millisecond)
    edge.drag(held(0, -1), 10).should_not be_nil
    edge.drag(held(0, -9), 10).should be_nil
  end

  it "drops a tick that arrives after the drag ended" do
    edge = TUIUtil::EdgeScroll.new(interval: 1.millisecond)
    msg = edge.drag(held(0, -1), 10).try(&.call) || fail "no tick"
    edge.stop
    edge.update(msg) { fail "scrolled" }.should be_nil
  end

  it "counts margin rows as the edge and limits the speed" do
    edge = TUIUtil::EdgeScroll.new(margin: 1, interval: 1.millisecond)
    msg = edge.drag(held(0, 0), 10).try(&.call) || fail "no tick"
    edge.update(msg) { |rows| rows.should eq -1 }
    edge.stop
    msg = edge.drag(held(0, 90), 10).try(&.call) || fail "no tick"
    edge.update(msg) { |rows| rows.should eq TUIUtil::EdgeScroll::MAX_ROWS }
  end
end

describe TUIUtil::Divider do
  it "follows the pointer from where it was grabbed" do
    divider = TUIUtil::Divider(Symbol).new
    divider.handle(down(21), :side, TUIUtil::Axis::Row, 20).grabbed?.should be_true
    divider.handle(held(25), nil).moved?.should be_true
    divider.length.should eq 24
    divider.handle(held(25, 9), nil).stayed?.should be_true
    divider.handle(up(25), nil).dropped?.should be_true
    divider.dragging?.should be_false
    divider.target.should eq :side
  end

  it "follows rows when the parts are stacked" do
    divider = TUIUtil::Divider(Symbol).new
    divider.handle(down(3, 5), :top, TUIUtil::Axis::Column, 5)
    divider.handle(held(30, 8), nil)
    divider.length.should eq 8
  end

  it "ignores presses beside a divider" do
    divider = TUIUtil::Divider(Symbol).new
    divider.handle(down(3), nil).ignored?.should be_true
    divider.handle(held(4), :side).ignored?.should be_true
  end
end

private class Tock < TUIUtil::Timer::TickMsg
end

describe TUIUtil::Timer do
  it "fires once for its last start" do
    timer = TUIUtil::Timer.new
    first = timer.start(1.millisecond).call || fail "no tick"
    last = timer.start(1.millisecond).call || fail "no tick"
    timer.handle(first).ignored?.should be_true
    timer.running?.should be_true
    timer.handle(last).fired?.should be_true
    timer.running?.should be_false
    timer.handle(last).ignored?.should be_true
  end

  it "ignores ticks of other timers and those after a stop" do
    timer = TUIUtil::Timer.new
    msg = timer.start(1.millisecond).call || fail "no tick"
    other = TUIUtil::Timer.new
    other.start(1.millisecond)
    other.handle(msg).ignored?.should be_true
    timer.stop
    timer.handle(msg).ignored?.should be_true
  end

  it "sends the class of message it is given" do
    timer = TUIUtil::Timer.new
    msg = timer.start(1.millisecond, Tock).call
    msg.should be_a Tock
    timer.handle(msg.as(TUIUtil::Msg)).fired?.should be_true
  end

  it "keeps the ticks of behaviours apart" do
    msg = TUIUtil::Blink.new(speed: 1.millisecond).focus.try(&.call)
    msg.should be_a TUIUtil::Blink::TickMsg
    msg.should_not be_a TUIUtil::EdgeScroll::TickMsg
  end
end

describe TUIUtil::Blink do
  it "switches the cursor on its own ticks only" do
    blink = TUIUtil::Blink.new(speed: 1.millisecond)
    other = TUIUtil::Blink.new(speed: 1.millisecond)
    msg = blink.focus.try(&.call) || fail "no tick"
    other.focus
    blink.visible?.should be_true
    other.update(msg).should be_nil
    other.visible?.should be_true
    blink.update(msg).should_not be_nil
    blink.visible?.should be_false
  end

  it "drops the ticks of an earlier focus" do
    blink = TUIUtil::Blink.new(speed: 1.millisecond)
    msg = blink.focus.try(&.call) || fail "no tick"
    blink.reset
    blink.update(msg).should be_nil
    blink.visible?.should be_true
    blink.blur
    blink.visible?.should be_false
  end

  it "does not tick for a static or hidden cursor" do
    blink = TUIUtil::Blink.new(TUIUtil::Blink::Mode::Static)
    blink.focus.should be_nil
    blink.visible?.should be_true
    blink.mode = TUIUtil::Blink::Mode::Hide
    blink.visible?.should be_false
  end
end

describe "TUIUtil::Scroll sideways" do
  it "scrolls columns with shift and the wheel" do
    scroll = TUIUtil::Scroll.new(50, 10, step: 3, column_step: 4)
    scroll.columns = 30
    scroll.width = 20
    scroll.handle(down(0, button: Button::WheelDown, shift: true)).scrolled?.should be_true
    {scroll.column, scroll.offset}.should eq({4, 0})
    scroll.by_columns(99)
    scroll.column.should eq 10
    scroll.width = 28
    scroll.column.should eq 2
  end

  it "scrolls lines with shift when the content is not wider" do
    scroll = TUIUtil::Scroll.new(50, 10, step: 3)
    scroll.handle(down(0, button: Button::WheelDown, shift: true))
    scroll.offset.should eq 3
    scroll.handle(down(0, button: Button::WheelRight)).ignored?.should be_true
  end
end

describe TUIUtil::MouseMsg do
  it "tells the lines the wheel turned with or without shift" do
    down(0, button: Button::WheelUp).wheel_lines.should eq -1
    down(0, button: Button::WheelDown, shift: true).wheel_lines.should eq 1
    down(0, button: Button::WheelLeft).wheel_lines.should eq 0
    down(0).wheel_lines.should eq 0
  end
end

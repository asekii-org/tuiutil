require "./spec_helper"

private def feed(bytes : String) : Array(TUIUtil::Msg)
  TUIUtil::InputParser.new.feed(bytes.to_slice)
end

describe "TUIUtil mouse input" do
  it "decodes SGR wheel reports with modifiers" do
    m = feed("\e[<69;10;4M").first.as(TUIUtil::MouseMsg)
    m.button.should eq(TUIUtil::MouseMsg::Button::WheelDown)
    m.shift?.should be_true
    {m.x, m.y}.should eq({9, 3})
  end

  it "decodes presses and releases" do
    feed("\e[<0;1;1M").first.as(TUIUtil::MouseMsg).button.left?.should be_true
    feed("\e[<0;1;1m").first.as(TUIUtil::MouseMsg).release?.should be_true
  end

  it "decodes moves with and without a button" do
    m = feed("\e[<32;5;5M").first.as(TUIUtil::MouseMsg)
    {m.button.left?, m.motion?, m.x, m.y}.should eq({true, true, 4, 4})
    m = feed("\e[<35;5;5M").first.as(TUIUtil::MouseMsg)
    {m.button.none?, m.motion?, m.x, m.y}.should eq({true, true, 4, 4})
    feed("\e[<96;5;5M").should be_empty
  end

  it "reads a cursor report only while one is expected" do
    feed("\e[1;2R").first.to_s.should eq("shift+f3")
    parser = TUIUtil::InputParser.new
    parser.expect_cursor = true
    msgs = parser.feed("\e[7;2R\e[1;2R".to_slice)
    msgs.first.as(TUIUtil::CursorMsg).row.should eq(6)
    msgs.last.to_s.should eq("shift+f3")
  end

  it "moves an event and keeps its flags" do
    m = feed("\e[<20;10;4m").first.as(TUIUtil::MouseMsg).at(1, 2)
    {m.x, m.y, m.release?, m.shift?, m.ctrl?, m.alt?}.should eq({1, 2, true, true, true, false})
  end

  it "keeps keys after a report" do
    msgs = feed("\e[<64;1;1Mq")
    msgs.size.should eq(2)
    msgs.last.to_s.should eq("q")
  end
end

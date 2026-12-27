require "./spec_helper"

private def click(y : Int32) : TUIUtil::MouseMsg
  TUIUtil::MouseMsg.new(TUIUtil::MouseMsg::Button::Left, 3, y)
end

# Yields a locator over a renderer writing to a pipe, and the renderer.
private def locator(alt_screen : Bool = false, &)
  r, w = IO.pipe
  renderer = TUIUtil::Renderer.new(w, alt_screen: alt_screen)
  yield TUIUtil::MouseLocator.new(renderer), renderer
ensure
  w.try &.close
  r.try &.close
end

describe TUIUtil::MouseLocator do
  it "holds events until the terminal answers, then gives view rows" do
    locator do |locator, renderer|
      renderer.render("a\nb\nc")
      asked = 0
      locator.locate(click(11)) { asked += 1 }.should be_nil
      locator.locate(click(12)) { asked += 1 }.should be_nil
      asked.should eq(1)
      locator.asking?.should be_true
      # The cursor is on the last of three lines, so the frame starts at row 10.
      locator.answer(12).map { |m| {m.x, m.y} }.should eq([{3, 1}, {3, 2}])
      locator.asking?.should be_false
      locator.locate(click(10)) { asked += 1 }.try(&.y).should eq(0)
      locator.locate(click(9)) { asked += 1 }.try(&.y).should eq(-1)
      asked.should eq(1)
    end
  end

  it "asks again once the frame changes height" do
    locator do |locator, renderer|
      renderer.render("a\nb")
      locator.locate(click(5)) { }
      locator.answer(5)
      renderer.render("x\ny")
      locator.locate(click(5)) { fail "asked" }.try(&.y).should eq(1)
      renderer.render("x\ny\nz")
      asked = false
      locator.locate(click(5)) { asked = true }.should be_nil
      asked.should be_true
    end
  end

  it "drops events when the frame moved before the answer" do
    locator do |locator, renderer|
      renderer.render("a\nb")
      locator.locate(click(5)) { }
      renderer.render("a\nb\nc")
      locator.answer(5).should be_empty
      locator.asking?.should be_false
    end
  end

  it "gives up on the open question only" do
    locator do |locator, renderer|
      renderer.render("a")
      locator.locate(click(0)) { }
      first = locator.question
      locator.answer(0)
      renderer.render("a\nb")
      locator.locate(click(0)) { }
      locator.give_up(first).should be_false
      locator.asking?.should be_true
      locator.give_up(locator.question).should be_true
      locator.asking?.should be_false
    end
  end

  it "counts the lines dropped from a view taller than the screen" do
    pty = Xpty::UnixPty.new(40, 4)
    begin
      renderer = TUIUtil::Renderer.new(pty.slave)
      locator = TUIUtil::MouseLocator.new(renderer)
      renderer.render((0..9).join('\n'))
      locator.locate(click(0)) { }.should be_nil
      # Four of ten lines fit, so the first row shows line 6 and the cursor is on the last row.
      locator.answer(3).map(&.y).should eq([6])
      locator.locate(click(3)) { fail "asked" }.try(&.y).should eq(9)
    ensure
      pty.close
    end
  end

  it "never asks on the alternate screen" do
    locator(alt_screen: true) do |locator, renderer|
      renderer.render("a\nb")
      locator.locate(click(1)) { fail "asked" }.try(&.y).should eq(1)
    end
  end
end

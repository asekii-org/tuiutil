require "./spec_helper"

private def mouse(button : TUIUtil::MouseMsg::Button, y : Int32, **options) : TUIUtil::MouseMsg
  TUIUtil::MouseMsg.new(button, 0, y, **options)
end

describe TUIUtil::ClickTracker do
  it "counts a click when the left button is released where it was pressed" do
    clicks = TUIUtil::ClickTracker.new
    clicks.click?(mouse(:left, 2)).should be_false
    clicks.click?(mouse(:left, 2, release: true)).should be_true
    clicks.click?(mouse(:left, 2, release: true)).should be_false
  end

  it "keeps the press while the pointer moves" do
    clicks = TUIUtil::ClickTracker.new
    clicks.click?(mouse(:left, 2))
    clicks.click?(mouse(:left, 3, motion: true)).should be_false
    clicks.click?(mouse(:left, 2, release: true)).should be_true
  end

  it "drops the press when released elsewhere, or after another button or the wheel" do
    clicks = TUIUtil::ClickTracker.new
    clicks.click?(mouse(:left, 2))
    clicks.click?(mouse(:left, 3, release: true)).should be_false
    {TUIUtil::MouseMsg::Button::Right, TUIUtil::MouseMsg::Button::WheelDown}.each do |other|
      clicks.click?(mouse(:left, 2))
      clicks.click?(mouse(other, 2)).should be_false
      clicks.click?(mouse(:left, 2, release: true)).should be_false
    end
  end

  it "never counts a click on nothing" do
    clicks = TUIUtil::ClickTracker.new
    clicks.click?(mouse(:left, 2), nil)
    clicks.click?(mouse(:left, 2, release: true), nil).should be_false
  end
end

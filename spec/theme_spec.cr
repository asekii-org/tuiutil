require "./spec_helper"
require "../src/tuiutil/style"

private def theme(base = "#000000", text = "#ffffff", **colors)
  TUIUtil::Theme.derive(**{
    base: base, text: text, primary: "#ffff00", secondary: "#00ffff", tertiary: "#0000ff",
    error: "#ff0000", warning: "#ff8000", info: "#0080ff", success: "#00ff00",
  }.merge(colors))
end

private def hex(s : String) : TUIUtil::Color
  TUIUtil::Color.parse?(s).not_nil!
end

describe TUIUtil::Color do
  it "blends two colors" do
    black, white = hex("#000000"), hex("#ffffff")
    black.blend(white, 0.0).should eq black
    black.blend(white, 0.2).should eq hex("#333333")
    black.blend(white, 1.0).should eq white
    black.blend(white, 7.0).should eq white
    white.blend(black, 0.2).should eq hex("#cccccc")
  end

  it "blends palette colors as 24-bit colors" do
    TUIUtil::Color.basic(9).blend(TUIUtil::Color.indexed(16), 0.0).should eq hex("#ff0000")
  end
end

describe TUIUtil::Theme do
  it "derives the roles that are not given" do
    theme = theme()
    theme.border.focus.should eq hex("#ffff00")
    theme.status.destructive.should eq theme.status.error
    theme.diff.insert.code.should eq hex("#003300")
    theme.diff.insert.gutter.should eq hex("#002100")
    theme.diff.delete.code.should eq hex("#260000")
    theme.diff.delete.gutter.should eq hex("#140000")
  end

  it "takes given colors over derived ones" do
    theme = theme(destructive: TUIUtil::Color.basic(1), keyword: "#123456")
    theme.status.destructive.base.should eq TUIUtil::Color.basic(1)
    theme.syntax.keyword.should eq hex("#123456")
  end

  it "picks readable text for the primary color" do
    theme().text.on_primary.should eq hex("#000000")
    theme("#ffffff", "#000000").text.on_primary.should eq hex("#000000")
  end

  it "tells dark from light" do
    theme().dark?.should be_true
    theme("#ffffff", "#000000").dark?.should be_false
  end

  it "replaces single roles" do
    theme = theme()
    changed = theme.copy_with(border: theme.border.copy_with(focus: hex("#010203")))
    changed.border.focus.should eq hex("#010203")
    changed.border.base.should eq theme.border.base
  end

  it "colors a style" do
    style = TUIUtil::Style.new.border_foreground(theme.border.focus)
    style.border_top_foreground.should eq hex("#ffff00")
  end

  it "refuses text that is no color" do
    expect_raises(ArgumentError, "Invalid color: \"red\"") { theme(error: "red") }
  end
end

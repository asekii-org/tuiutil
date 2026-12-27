require "./spec_helper"

private def parse(name : String) : String?
  TUIUtil::Key.parse(name).try(&.to_s)
end

private def map_error(*entries : String) : String
  expect_raises(TUIUtil::Error) { TUIUtil::KeyMap.parse(entries.to_a) }.message.not_nil!
end

# Records the keys it gets and quits on enter.
private class Recorder < TUIUtil::Model
  getter keys = [] of String

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    return nil unless msg.is_a?(TUIUtil::KeyMsg)
    @keys << msg.key.to_s
    msg.key.to_s == "enter" ? TUIUtil::QUIT : nil
  end

  def view : String
    @keys.join(' ')
  end
end

describe "TUIUtil::Key.parse" do
  it "names keys the way bindings match them" do
    {
      "a" => "a", "G" => "G", "shift+g" => "G", "space" => "space", "ctrl+space" => "ctrl+space",
      "ctrl+j" => "ctrl+j", "alt+W" => "alt+shift+w", "alt+shift+w" => "alt+shift+w", "alt+<" => "alt+<",
      "shift+tab" => "shift+tab", "enter" => "enter", "shift+enter" => "shift+enter", "f12" => "f12",
      "+" => "+", "ctrl++" => "ctrl++", "pgdown" => "pgdown", "/" => "/",
      "ctrl+i" => "tab", "ctrl+m" => "enter", "ctrl+[" => "esc", "ctrl+alt+i" => "ctrl+alt+i",
    }.each do |name, expected|
      parse(name).should eq(expected)
    end
  end

  it "types the character of a plain key" do
    TUIUtil::Key.parse("G").not_nil!.char?.should eq('G')
    TUIUtil::Key.parse("space").not_nil!.char?.should eq(' ')
    TUIUtil::Key.parse("ctrl+a").not_nil!.char?.should be_nil
  end

  it "rejects unknown names and modifiers" do
    %w(nope ctrl+nope hyper+a +a ctrl+ ctrl+shift).each { |name| parse(name).should be_nil }
    parse("").should be_nil
  end
end

# The names of the keys *map* presses in place of *key*, or nil.
private def replacement(map : TUIUtil::KeyMap, key : String) : Array(String)?
  map[TUIUtil::Key.parse(key) || raise "unknown key #{key}"]?.try(&.map(&.to_s))
end

describe TUIUtil::KeyMap do
  it "presses the mapped keys in place of a key" do
    map = TUIUtil::KeyMap.parse(["ctrl+j=down", "s=: w enter", "q="])
    replacement(map, "ctrl+j").should eq(["down"])
    replacement(map, "s").should eq([":", "w", "enter"])
    replacement(map, "q").not_nil!.should be_empty
    replacement(map, "x").should be_nil
  end

  it "maps the = key" do
    replacement(TUIUtil::KeyMap.parse(["==enter"]), "=").should eq(["enter"])
  end

  it "keeps the last entry for a key" do
    map = TUIUtil::KeyMap.parse(["j=down", "j=up"])
    replacement(map, "j").should eq(["up"])
  end

  it "reports entries without = or with unknown keys" do
    map_error("ctrl+j").should eq(%(expected KEY=KEYS but got "ctrl+j"))
    map_error("ctrl+nope=down").should eq(%(unknown key "ctrl+nope" in "ctrl+nope=down"))
    map_error("j=dwon").should eq(%(unknown key "dwon" in "j=dwon"))
  end

  it "leaves the model as it is when empty" do
    model = Recorder.new
    TUIUtil::KeyMap.new.wrap(model).should be(model)
  end

  it "gives the model the mapped keys without mapping them again" do
    model = Recorder.new
    test = TUIUtil::Test.new(model, key_map: TUIUtil::KeyMap.parse(["j=k", "k=j", "x=", "s=a b"]))
    test.press("j", "k", "x", "s", "z")
    model.keys.should eq(%w(k j a b z))
    test.screen.should eq("k j a b z")
  end

  it "stops at a key that ends the program" do
    model = Recorder.new
    test = TUIUtil::Test.new(model, key_map: TUIUtil::KeyMap.parse(["s=a enter b"]))
    test.press("s")
    test.quit?.should be_true
    model.keys.should eq(%w(a enter))
  end
end

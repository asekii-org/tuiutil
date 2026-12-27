require "./spec_helper"
require "vtutil/vt"
require "../src/tuiutil/spec"

private REPORTS = "\e[?31u"

private def describe_msg(msg : TUIUtil::Msg) : String
  case msg
  when TUIUtil::KeyMsg        then "#{msg.repeat? ? "repeat" : "press"} #{msg}"
  when TUIUtil::KeyReleaseMsg then "release #{msg}"
  when TUIUtil::ModifierMsg   then "#{msg.release? ? "release" : "press"} #{msg.right? ? "right " : ""}#{msg.modifier.to_s.downcase}"
  else                             msg.class.name
  end
end

private def events(*chunks : String) : Array(String)
  parser = TUIUtil::InputParser.new
  parser.key_events = true
  parser.feed(REPORTS.to_slice, false)
  chunks.to_a.flat_map { |chunk| parser.feed(chunk.to_slice, false).map { |msg| describe_msg(msg) } }
end

private def down(name : String, repeat = false) : TUIUtil::KeyMsg
  TUIUtil::KeyMsg.new(TUIUtil::Key.parse(name).not_nil!, repeat: repeat, release_follows: true)
end

private def plain(name : String) : TUIUtil::KeyMsg
  TUIUtil::KeyMsg.new(TUIUtil::Key.parse(name).not_nil!)
end

private def up(name : String) : TUIUtil::KeyReleaseMsg
  TUIUtil::KeyReleaseMsg.new(TUIUtil::Key.parse(name).not_nil!)
end

private def modifier(which : TUIUtil::ModifierMsg::Modifier, release = false) : TUIUtil::ModifierMsg
  TUIUtil::ModifierMsg.new(which, release: release)
end

private class Recorder < TUIUtil::Model
  getter seen = [] of String

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    @seen << describe_msg(msg) unless msg.is_a?(TUIUtil::ResizeMsg)
    nil
  end

  def view : String
    ""
  end
end

describe "key events" do
  it "tell presses, repeats and releases apart in every form" do
    events("\e[97;1;97u", "\e[97;1:2;97u", "\e[97;1:3u").should eq ["press a", "repeat a", "release a"]
    events("\e[A", "\e[1;1:2A", "\e[1;1:3A").should eq ["press up", "repeat up", "release up"]
    events("\e[5~", "\e[5;1:3~").should eq ["press pgup", "release pgup"]
    events("\e[13u", "\e[13;1:3u").should eq ["press enter", "release enter"]
  end

  it "release the key that was pressed, whatever the modifiers are by then" do
    events("\e[49:33;2;33u", "\e[49;1:3u").should eq ["press !", "release !"]
    events("\e[99;5u", "\e[99;1:3u").should eq ["press ctrl+c", "release ctrl+c"]
  end

  it "drop a release without its press" do
    events("\e[13;1:3u", "\e[1;1:3A").should be_empty
  end

  it "take the text the terminal gives, as of another layout or caps lock" do
    events("\e[113;1;64u", "\e[97;65;65u").should eq ["press @", "press A"]
    events("\e[0;;229u", "\e[0;;26085:26412u").should eq ["press å", "press 日", "press 本"]
  end

  it "tell of modifier keys" do
    events("\e[57441;2u", "\e[57441;1:3u", "\e[57449;3u", "\e[57444;9u", "\e[57444;9:2u")
      .should eq ["press shift", "release shift", "press right alt", "press super"]
  end

  it "promise a release only where the terminal reports them" do
    parser = TUIUtil::InputParser.new
    parser.key_events = true
    key = -> { parser.feed("\e[97;1;97u".to_slice, false).first.as(TUIUtil::KeyMsg).release_follows? }
    key.call.should be_false
    parser.feed("\e[?5u".to_slice, false).should be_empty
    key.call.should be_false
    parser.feed(REPORTS.to_slice, false).should be_empty
    key.call.should be_true
    # A key sent as plain text has no release.
    parser.feed("a".to_slice, false).first.as(TUIUtil::KeyMsg).release_follows?.should be_false
  end

  it "make no messages unless asked for" do
    parser = TUIUtil::InputParser.new
    msgs = {"\e[A", "\e[1;1:3A", "\e[97;1:3u", "\e[57441;2u"}.to_a.flat_map { |bytes| parser.feed(bytes.to_slice, false) }
    msgs.map { |msg| describe_msg(msg) }.should eq ["press up"]
  end

  it "go through a key map" do
    model = Recorder.new
    test = TUIUtil::Test.new(model, key_map: TUIUtil::KeyMap.parse(["j=down", "x="]))
    test.hold("j", "x", repeats: 1)
    test.release("j", "x")
    model.seen.should eq ["press down", "repeat down", "release down"]
  end

  it "are asked for in place of the plain reports" do
    TUIUtil::Renderer.keyboard("alacritty", true)
      .should eq({TUIUtil::Renderer::KITTY_EVENTS_ON, TUIUtil::Renderer::KITTY_OFF})
    TUIUtil::Renderer.keyboard("linux", true).should eq({"", ""})
  end

  it "arrive from an emulated terminal" do
    emulator = VTUtil::Emulator.new(VTUtil::Terminal.new(10, 2))
    emulator.feed("#{TUIUtil::Renderer::KITTY_EVENTS_ON}\e[?u")
    parser = TUIUtil::InputParser.new
    parser.key_events = true
    shift = VTUtil::Mods::Shift
    emulator.key(VTUtil::KeyEvent.new(code: 'a'.ord.to_u32, shifted: 'A'.ord.to_u32, mods: shift, text: "A"))
    emulator.key(VTUtil::KeyEvent.new(code: 'a'.ord.to_u32, action: VTUtil::KeyAction::Release))
    emulator.key(VTUtil::KeyEvent.new(key: VTUtil::Key::LeftShift, action: VTUtil::KeyAction::Release))
    parser.feed(emulator.take_output, false).map { |msg| describe_msg(msg) }
      .should eq ["press A", "release A", "release shift"]
  end
end

describe TUIUtil::HeldKeys do
  it "follows keys down and up" do
    held = TUIUtil::HeldKeys.new
    held.handle(down("a")).pressed?.should be_true
    held.handle(down("a", repeat: true)).ignored?.should be_true
    held.handle(down("space")).pressed?.should be_true
    held.held?("a", "space").should be_true
    held.keys.map(&.code).should eq ["a", "space"]
    held.handle(up("a")).released?.should be_true
    held.held?("a", "space").should be_false
    held.held?("space").should be_true
  end

  it "holds nothing without release reports, and lets go when focus is lost" do
    held = TUIUtil::HeldKeys.new
    held.handle(plain("a")).ignored?.should be_true
    held.held?("a").should be_false
    held.handle(down("a"))
    held.handle(TUIUtil::FocusMsg.new(false)).cleared?.should be_true
    held.keys.should be_empty
  end
end

describe TUIUtil::KeyHold do
  it "tells a tap from holding" do
    hold = TUIUtil::KeyHold.new("space", span: 1.millisecond)
    seen = [] of TUIUtil::KeyHold::Gesture
    hold.update(down("space")) { |gesture| seen << gesture }
    hold.update(up("space")) { |gesture| seen << gesture }
    seen.map(&.to_s).should eq ["Tapped"]
    cmd = hold.update(down("space")) { |gesture| seen << gesture }
    tick = cmd.not_nil!.call.not_nil!
    hold.update(tick) { |gesture| seen << gesture }
    hold.held?.should be_true
    hold.update(down("space", repeat: true)) { |gesture| seen << gesture }
    hold.update(up("space")) { |gesture| seen << gesture }
    seen.map(&.to_s).should eq ["Tapped", "Held", "Released"]
    hold.held?.should be_false
  end

  it "ends with a tap when another key comes first" do
    hold = TUIUtil::KeyHold.new("space", span: 1.millisecond)
    seen = [] of TUIUtil::KeyHold::Gesture
    tick = hold.update(down("space")) { |gesture| seen << gesture }.not_nil!.call.not_nil!
    hold.update(down("x")) { |gesture| seen << gesture }
    hold.update(tick) { |gesture| seen << gesture }
    hold.update(up("space")) { |gesture| seen << gesture }
    seen.map(&.to_s).should eq ["Tapped"]
  end

  it "releases when focus is lost" do
    hold = TUIUtil::KeyHold.new("space", span: 1.millisecond)
    seen = [] of TUIUtil::KeyHold::Gesture
    tick = hold.update(down("space")) { |gesture| seen << gesture }.not_nil!.call.not_nil!
    hold.update(tick) { |gesture| seen << gesture }
    hold.update(TUIUtil::FocusMsg.new(false)) { |gesture| seen << gesture }
    seen.map(&.to_s).should eq ["Held", "Released"]
  end

  it "taps at once without release reports" do
    seen = [] of TUIUtil::KeyHold::Gesture
    TUIUtil::KeyHold.new("space").update(plain("space")) { |gesture| seen << gesture }.should be_nil
    seen.map(&.to_s).should eq ["Tapped"]
    expect_raises(ArgumentError) { TUIUtil::KeyHold.new("nokey") }
  end
end

describe TUIUtil::KeyCounter do
  it "counts quick presses of one key, without repeats" do
    counter = TUIUtil::KeyCounter.new(1.minute)
    counter.press(down("esc")).should eq 1
    counter.press(down("esc", repeat: true)).should eq 0
    counter.press(down("esc")).should eq 2
    counter.press(down("a")).should eq 1
    counter.press(down("a")).should eq 2
    counter.reset
    counter.press(down("a")).should eq 1
    slow = TUIUtil::KeyCounter.new(Time::Span.zero)
    slow.press(down("a"))
    slow.press(down("a")).should eq 1
  end
end

describe TUIUtil::ModifierTap do
  it "counts taps of a modifier alone" do
    tap = TUIUtil::ModifierTap.new(1.minute)
    tap.handle(modifier(:shift)).started?.should be_true
    tap.handle(modifier(:shift, release: true)).tapped?.should be_true
    tap.count.should eq 1
    tap.handle(modifier(:shift))
    tap.handle(modifier(:shift, release: true)).tapped?.should be_true
    tap.count.should eq 2
    tap.handle(modifier(:alt))
    tap.handle(modifier(:alt, release: true)).tapped?.should be_true
    tap.modifier.should eq TUIUtil::ModifierMsg::Modifier::Alt
    tap.count.should eq 1
  end

  it "is cancelled by what comes in between" do
    tap = TUIUtil::ModifierTap.new(1.minute)
    {down("A"), modifier(:ctrl), TUIUtil::MouseMsg.new(:left, 0, 0), TUIUtil::FocusMsg.new(false)}.each do |msg|
      tap.handle(modifier(:shift))
      tap.handle(msg).cancelled?.should be_true
      tap.handle(modifier(:shift, release: true)).ignored?.should be_true
      tap.count.should eq 0
    end
  end
end

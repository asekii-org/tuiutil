require "./spec_helper"

private def queries(colors = false) : {TUIUtil::Queries, IO::Memory}
  output = IO::Memory.new
  {TUIUtil::Queries.new(output, colors: colors), output}
end

private def parser : TUIUtil::InputParser
  TUIUtil::InputParser.new.tap(&.expect_replies = true)
end

# What *queries* makes of *bytes* from the terminal.
private def receive(queries : TUIUtil::Queries, bytes : String) : Array(TUIUtil::Msg)
  parser.feed(bytes.to_slice).compact_map { |msg| queries.receive(msg.as(TUIUtil::Queries::Reply)) }
end

private def modes(msgs : Array(TUIUtil::Msg)) : Array({Int32, TUIUtil::ModeState})
  msgs.map(&.as(TUIUtil::ModeMsg)).map { |msg| {msg.mode, msg.state} }
end

describe "TUIUtil::Color.parse_x11?" do
  it "reads the forms terminals report" do
    white = TUIUtil::Color.rgb(255, 255, 255)
    {"rgb:ffff/ffff/ffff", "rgb:f/ff/fff", "rgba:ffff/ffff/ffff/0000", "#fff", "#ffffffffffff"}.each do |text|
      TUIUtil::Color.parse_x11?(text).should eq white
    end
    TUIUtil::Color.parse_x11?("rgb:1e1e/2020/0000").should eq TUIUtil::Color.rgb(0x1e, 0x20, 0)
    {"", "?", "red", "rgb:ff/ff", "rgb:/ff/ff", "rgb:fffff/0/0", "rgb:gg/0/0", "#ffff"}.each do |text|
      TUIUtil::Color.parse_x11?(text).should be_nil
    end
  end
end

describe TUIUtil::ColorsMsg do
  it "tells dark from light" do
    black, white, grey = {0, 255, 100}.map { |part| TUIUtil::Color.rgb(part, part, part) }
    TUIUtil::ColorsMsg.new(black, white).dark?.should be_true
    TUIUtil::ColorsMsg.new(white, black).dark?.should be_false
    TUIUtil::ColorsMsg.new(grey).dark?.should be_true
    TUIUtil::ColorsMsg.new(grey, black).dark?.should be_false
  end
end

describe TUIUtil::Queries do
  it "tells the state of a mode" do
    subject, output = queries
    subject.ask_mode(2026)
    output.to_s.should eq "\e[?2026$p\e[c"
    modes(receive(subject, "\e[?2026;2$y")).should eq [{2026, TUIUtil::ModeState::Reset}]
    subject.pending?.should be_true
    receive(subject, "\e[?62;4c").should be_empty
    subject.pending?.should be_false
  end

  it "takes a mode for unknown when the end comes without an answer" do
    subject, _ = queries
    subject.ask_mode(1)
    subject.ask_mode(2)
    modes(receive(subject, "\e[?62c\e[?2;1$y\e[?62c")).should eq [
      {1, TUIUtil::ModeState::Unknown}, {2, TUIUtil::ModeState::Set},
    ]
  end

  it "gives up a silent question once" do
    subject, _ = queries
    subject.ask_mode(1)
    subject.give_up(subject.number).should be_a TUIUtil::ModeMsg
    subject.give_up(subject.number).should be_nil
    subject.pending?.should be_false
  end

  it "says which states can be used" do
    TUIUtil::ModeState.values.select(&.supported?).map(&.value).should eq [1, 2, 3]
  end

  it "tells the colors once, and again after a change" do
    subject, output = queries(colors: true)
    subject.announce
    output.to_s.should eq "\e[?2031h\e]10;?\e\\\e]11;?\e\\\e[c"
    dark = "\e]10;rgb:ff/ff/ff\a\e]11;rgb:00/00/00\a\e[?62c"
    msg = receive(subject, dark).first.as(TUIUtil::ColorsMsg)
    msg.background.should eq TUIUtil::Color.rgb(0, 0, 0)
    msg.text.should eq TUIUtil::Color.rgb(255, 255, 255)
    subject.pending?.should be_false

    output.clear
    receive(subject, "\e[?997;2n").should be_empty
    output.to_s.should eq "\e]10;?\e\\\e]11;?\e\\\e[c"
    receive(subject, dark).should be_empty
    receive(subject, "\e]10;rgb:00/00/00\a\e]11;rgb:ff/ff/ff\a").size.should eq 1
  end

  it "asks for no colors by itself" do
    subject, output = queries
    subject.announce
    subject.withdraw
    receive(subject, "\e[?997;1n\e]11;rgb:0/0/0\a").should be_empty
    output.to_s.should be_empty
  end
end

describe "answers of the terminal" do
  it "are read when split at any byte" do
    bytes = "\e]11;rgb:1/2/3\e\\\e[?997;1n\e[?2026;2$y".to_slice
    (6...bytes.size).each do |at|
      reader = parser
      msgs = reader.feed(bytes[0, at], false) + reader.feed(bytes[at..], false)
      msgs.map(&.as(TUIUtil::Queries::Reply).body).should eq ["11;rgb:1/2/3", "?997;1n", "?2026;2$y"]
    end
  end

  it "are dropped when no one expects them" do
    TUIUtil::InputParser.new.feed("\e]11;rgb:1/2/3\e\\\e[?997;1n\e[?62c".to_slice).should be_empty
  end
end

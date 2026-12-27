require "./spec_helper"

describe TUIUtil::Clipboard do
  it "reads back the text it writes for a terminal" do
    sequence = TUIUtil::Clipboard.osc52("héllo")
    sequence.should start_with "\e]52;c;"
    TUIUtil::Clipboard.parse(sequence.lchop("\e]").rchop('\a')).should eq "héllo"
  end

  it "finds no text in a request, another reply or broken data" do
    TUIUtil::Clipboard.parse("52;c;?").should be_nil
    TUIUtil::Clipboard.parse("11;rgb:00/00/00").should be_nil
    TUIUtil::Clipboard.parse("52;c;*").should be_nil
  end

  it "turns the answer to a request into a message, also when it comes in pieces" do
    parser = TUIUtil::InputParser.new
    parser.expect_clipboard = true
    parser.feed("\e]52;c;aG".to_slice).should be_empty
    msgs = parser.feed("k=\e\\x".to_slice)
    msgs.compact_map(&.as?(TUIUtil::ClipboardMsg)).map(&.text).should eq ["hi"]
    msgs.compact_map(&.as?(TUIUtil::KeyMsg)).map(&.key.to_s).should eq ["x"]
  end

  it "drops a clipboard reply no one asked for" do
    TUIUtil::InputParser.new.feed("\e]52;c;aGk=\a".to_slice).should be_empty
  end
end

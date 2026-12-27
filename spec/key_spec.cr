require "./spec_helper"

# Returns the names of the messages *chunks* make when each arrives in its own read, flushed only at the end.
private def parse(*chunks : String | Bytes) : Array(String)
  parser = TUIUtil::InputParser.new
  msgs = chunks.flat_map { |chunk| parser.feed(chunk.to_slice, flush: false) }
  msgs.concat(parser.feed(Bytes.empty, flush: true))
  msgs.map do |msg|
    case msg
    when TUIUtil::KeyMsg   then msg.key.to_s
    when TUIUtil::PasteMsg then "paste:#{msg.text}"
    else                        msg.class.name.split("::").last
    end
  end
end

describe TUIUtil::InputParser do
  describe "split reads" do
    it "joins an escape sequence split anywhere" do
      parse("\e", "[A").should eq ["up"]
      parse("\e[", "A").should eq ["up"]
      parse("\e[1;", "5C").should eq ["ctrl+right"]
      parse("\e[<0;", "5;7M").should eq ["MouseMsg"]
    end

    it "joins a character split between reads" do
      parse(Bytes[0xc3], Bytes[0xa9]).should eq ["é"]
    end

    it "reads a lone esc once no more bytes come" do
      parse("\e").should eq ["esc"]
    end

    it "keeps a paste open until its end arrives whole" do
      parse("\e[20", "0~hi\e[201~").should eq ["paste:hi"]
      parse("\e[200~hi\e[20", "1~", "x").should eq ["paste:hi", "x"]
      parse("\e[200~a\e", "[201~", "\u0003").should eq ["paste:a", "ctrl+c"]
    end

    it "keeps bytes that only look like the end of a paste" do
      parse("\e[200~a\e[2", "0x\e[201~").should eq ["paste:a\e[20x"]
    end

    it "does not hold back input outside a paste once flushed" do
      parser = TUIUtil::InputParser.new
      parser.feed("\e[200~ab".to_slice, flush: false)
      parser.pending?.should be_false
      parser.feed("\e[".to_slice, flush: false)
      parser.pending?.should be_false
    end
  end

  describe "legacy keys" do
    it "names control keys" do
      parse("\u0000", "\u0008", "\u001f", "\r", "\t", "\u007f").should eq ["ctrl+space", "ctrl+h", "ctrl+_", "enter",
                                                                           "tab", "backspace"]
    end

    it "names alt keys" do
      parse("\eb").should eq ["alt+b"]
      parse("\eA").should eq ["alt+shift+a"]
      parse("\e\u007f").should eq ["alt+backspace"]
      parse("\e<").should eq ["alt+<"]
    end

    it "names keys with modifiers" do
      parse("\e[1;2A", "\e[3;5~", "\e[Z", "\e[1;9D").should eq ["shift+up", "ctrl+delete", "shift+tab", "super+left"]
    end

    it "reads function keys up to f20" do
      parse("\eOP", "\e[24~", "\e[25~", "\e[34~").should eq ["f1", "f12", "f13", "f20"]
    end

    it "reads SS3 keys with modifiers and the application keypad" do
      parse("\eO2A", "\eOM", "\eO2M", "\eOq", "\eOk").should eq ["shift+up", "enter", "shift+enter", "1", "+"]
    end

    it "reads rxvt's modified keys" do
      parse("\e[a", "\eOc", "\e[2$", "\e[3^", "\e\e[A").should eq ["shift+up", "ctrl+right", "shift+insert",
                                                                   "ctrl+delete", "alt+up"]
    end

    it "reads the Linux console's function keys" do
      parse("\e[[A", "\e[[E").should eq ["f1", "f5"]
    end

    it "reads alt with [ and O once nothing follows" do
      parse("\e[").should eq ["alt+["]
      parse("\eO").should eq ["alt+shift+o"]
    end
  end

  describe "modifyOtherKeys" do
    it "reads CSI 27 ; mods ; code ~" do
      parse("\e[27;2;13~", "\e[27;5;13~", "\e[27;5;9~", "\e[27;6;65~").should eq ["shift+enter", "ctrl+enter",
                                                                                  "ctrl+tab", "ctrl+shift+a"]
    end
  end

  describe "kitty keyboard protocol" do
    it "reads keys with modifiers" do
      parse("\e[13;2u", "\e[99;5u", "\e[27u", "\e[127;5u", "\e[32;5u").should eq ["shift+enter", "ctrl+c", "esc",
                                                                                  "ctrl+backspace", "ctrl+space"]
    end

    it "names shifted keys as their legacy encoding does" do
      parse("\e[97:65;6u", "\e[44:60;4u", "\e[97;4u", "\e[127;2u").should eq ["ctrl+shift+a", "alt+<",
                                                                              "alt+shift+a", "backspace"]
    end

    it "types the text of keys with shift alone" do
      parse("\e[97:65;2u", "\e[49:33;2u").should eq ["A", "!"]
    end

    it "reads super and function keys" do
      parse("\e[97;9u", "\e[57376u", "\e[57399u", "\e[57399;5u").should eq ["super+a", "f13", "0", "ctrl+0"]
    end

    it "drops releases and modifier keys" do
      parse("\e[97;1:3u", "\e[57441;2u").should be_empty
    end
  end

  describe "terminal replies" do
    it "drops OSC and DCS strings" do
      parse("\e]11;rgb:0000/0000/0000\e\\x").should eq ["x"]
      parse("\e]11;rgb:0", "000\a").should be_empty
      parse("\eP1+r\e\\").should be_empty
    end

    it "drops mode and protocol reports" do
      parse("\e[?2004;1$y", "\e[?5u", "\e[>1;2c").should be_empty
    end
  end
end

describe TUIUtil::Key do
  it "puts super after alt in the keystroke" do
    TUIUtil::Key.new("a", ctrl: true, alt: true, shift: true, super: true).to_s.should eq "ctrl+alt+super+shift+a"
  end

  it "types no character with super held" do
    TUIUtil::Key.new("a", "a", super: true).char?.should be_nil
  end
end

describe "TUIUtil::Program.read_input" do
  it "reads a lone esc once the rest does not come" do
    reader, writer = IO.pipe
    keys = [] of String
    writer.write("\e".to_slice)
    spawn do
      sleep TUIUtil::Program::ESCAPE_WAIT * 3
      writer.write("x".to_slice)
      writer.close
    end
    TUIUtil::Program.read_input(reader, TUIUtil::InputParser.new) do |msgs|
      msgs.each { |m| keys << m.as(TUIUtil::KeyMsg).key.to_s }
      true
    end
    keys.should eq ["esc", "x"]
  end

  it "joins a sequence whose rest comes soon" do
    reader, writer = IO.pipe
    keys = [] of String
    writer.write("\e[".to_slice)
    spawn do
      sleep TUIUtil::Program::ESCAPE_WAIT / 5
      writer.write("A".to_slice)
      writer.close
    end
    TUIUtil::Program.read_input(reader, TUIUtil::InputParser.new) do |msgs|
      msgs.each { |m| keys << m.as(TUIUtil::KeyMsg).key.to_s }
      true
    end
    keys.should eq ["up"]
  end

  it "stops when the block says so" do
    reader, writer = IO.pipe
    writer.write("ab".to_slice)
    calls = 0
    TUIUtil::Program.read_input(reader, TUIUtil::InputParser.new) do
      calls += 1
      false
    end
    calls.should eq 1
    writer.close
  end
end

describe TUIUtil::Renderer do
  it "turns on the kitty protocol, and modifyOtherKeys only for xterm's kind" do
    TUIUtil::Renderer.keyboard("xterm-kitty")[0].should eq TUIUtil::Renderer::KITTY_ON + TUIUtil::Renderer::MODIFY_ON
    TUIUtil::Renderer.keyboard("alacritty").should eq({TUIUtil::Renderer::KITTY_ON, TUIUtil::Renderer::KITTY_OFF})
    TUIUtil::Renderer.keyboard("linux").should eq({"", ""})
    TUIUtil::Renderer.keyboard(nil).should eq({"", ""})
  end
end

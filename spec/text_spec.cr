require "./spec_helper"

private alias Ansi = TUIUtil::Ansi

describe TUIUtil::Ansi do
  it "maps bytes to columns" do
    [0, 1, 2, 4, 5].map { |offset| Ansi.width_at("a世b", offset) }.should eq [0, 1, 1, 3, 4]
    Ansi.width_at("a", 99).should eq 1
  end

  it "maps columns to bytes" do
    [-1, 0, 1, 2, 3, 4, 99].map { |column| Ansi.byte_at("a世b", column) }.should eq [0, 0, 1, 1, 4, 5, 5]
    Ansi.byte_at("", 0).should eq 0
  end

  it "keeps clusters whole and skips escape sequences" do
    Ansi.byte_at("e\u{301}x", 1).should eq 3
    Ansi.width_at("e\u{301}x", 1).should eq 0
    Ansi.byte_at("\e[1mab", 1).should eq 5
    Ansi.width_at("\e[1mab", 5).should eq 1
  end

  it "links each line" do
    Ansi.link("a\nb", "http://x").should eq "\e]8;;http://x\e\\a\e]8;;\e\\\n\e]8;;http://x\e\\b\e]8;;\e\\"
    Ansi.width(Ansi.link("abc", "http://x")).should eq 3
    Ansi.link("a", "u\e\\\a").should eq "\e]8;;u\\\e\\a\e]8;;\e\\"
    Ansi.link("a", "").should eq "a"
  end
end

require "./spec_helper"

describe TUIUtil::Ansi::Profile do
  it "keeps sub-parameters together when it reduces colors" do
    text = "\e[0;4:3;58;2;255;0;0mx\e[4:0m"
    TUIUtil::Ansi::Profile::TrueColor.convert(text).should eq text
    TUIUtil::Ansi::Profile::ANSI256.convert(text).should eq "\e[;4:3;58:5:196mx\e[4:0m"
    TUIUtil::Ansi::Profile::ASCII.convert(text).should eq "\e[;4:3mx\e[4:0m"
  end

  it "reduces colors written with colons" do
    TUIUtil::Ansi::Profile::ANSI256.convert("\e[1;38:2::255:0:0mx").should eq "\e[1;38;5;196mx"
  end

  it "leaves links alone" do
    link = "\e]8;id=k;http://a.b\ax\e]8;;\a"
    TUIUtil::Ansi::Profile::ANSI.convert(link).should eq link
  end
end

require "./spec_helper"

describe "TUIUtil::Renderer.rows" do
  it "counts one row a line while the width holds or grows" do
    TUIUtil::Renderer.rows(["abcdef", "ab"], 6, 6).should eq 2
    TUIUtil::Renderer.rows(["abcdef", "ab"], 6, 10).should eq 2
  end

  it "counts the rows reflowed lines take once the terminal narrows" do
    TUIUtil::Renderer.rows(["abcdef", "", "abc"], 6, 4).should eq 4
    TUIUtil::Renderer.rows(["\e[1mabcdef\e[0m"], 6, 3).should eq 2
  end
end

describe "TUIUtil::Renderer.trim" do
  it "drops padding drawn in no style" do
    TUIUtil::Renderer.trim("Name    ").should eq "Name"
    TUIUtil::Renderer.trim("    ").should eq ""
    TUIUtil::Renderer.trim("\e[1mName\e[0m   ").should eq "\e[1mName\e[0m"
    TUIUtil::Renderer.trim("\e[1mName   \e[m").should eq "\e[1mName   \e[m"
  end

  it "keeps the escape sequences that end a padded line" do
    TUIUtil::Renderer.trim("a\e[0m  \e[0m ").should eq "a\e[0m\e[0m"
  end

  it "keeps spaces drawn in a style" do
    TUIUtil::Renderer.trim("\e[41m  Yes  \e[0m  ").should eq "\e[41m  Yes  \e[0m"
    TUIUtil::Renderer.trim("a b").should eq "a b"
  end

  it "keeps wide characters whole" do
    TUIUtil::Renderer.trim("日本  ").should eq "日本"
  end
end

describe TUIUtil::Renderer do
  it "rewinds no further than the rows a narrowed terminal keeps" do
    r, w = IO.pipe
    renderer = TUIUtil::Renderer.new(w)
    renderer.render("Name#{" " * 40}\n> abc#{" " * 40}")
    w.flush
    r.read_string(r.peek.size)
    renderer.@lines.should eq ["Name", "> abc"]
    TUIUtil::Renderer.rows(renderer.@lines, 45, 20).should eq 2
  end
end

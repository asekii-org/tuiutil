require "./spec_helper"

private def plain(view : String) : Array(String)
  TUIUtil::Ansi.strip(view).split('\n')
end

describe "TUIUtil.overlay" do
  it "draws a box over the middle" do
    base = (["......"] * 4).join('\n')
    plain(TUIUtil.overlay(base, "ab\nc", 6, 4)).should eq ["......", "..ab..", "..c ..", "......"]
  end

  it "adds missing lines and cuts the box at the height" do
    plain(TUIUtil.overlay("", "ab", 4, 3)).should eq ["", " ab"]
    plain(TUIUtil.overlay("....", "a\nb\nc", 4, 1)).should eq [".a.."]
  end

  it "draws a box at a place" do
    plain(TUIUtil.overlay("....\n....", "ab\nc", x: 1, y: 1)).should eq ["....", ".ab.", " c "]
  end

  it "cuts a box left of and above the view" do
    plain(TUIUtil.overlay("....\n....", "abc\ndef", x: -1, y: -1)).should eq ["ef..", "...."]
    plain(TUIUtil.overlay("....", "abc", x: -3, y: 0)).should eq ["...."]
    plain(TUIUtil.overlay("....", "世b", x: -1, y: 0)).should eq [" b.."]
  end

  it "keeps the columns next to a wide character cut in half" do
    plain(TUIUtil.overlay("世世世", "ab", x: 1, y: 0)).should eq [" ab 世"]
    plain(TUIUtil.overlay("世世", "ab", x: 1, y: 0)).should eq [" ab "]
  end
end

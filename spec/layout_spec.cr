require "./spec_helper"

private alias Size = TUIUtil::Size
private alias Layout = TUIUtil::Layout

describe TUIUtil::Rect do
  it "contains its cells but not its right and bottom edge" do
    rect = TUIUtil::Rect.new(2, 1, 3, 2)
    rect.contains?(2, 1).should be_true
    rect.contains?(4, 2).should be_true
    rect.contains?(5, 1).should be_false
    rect.contains?(2, 3).should be_false
  end
end

describe TUIUtil::Layout do
  describe ".lengths" do
    it "shares what fixed sizes and gaps leave among the fills" do
      Layout.lengths([Size.cells(10), Size.fill, Size.fill(3)], 52).should eq [10, 10, 30]
      Layout.lengths([Size.ratio(0.25), Size.fill], 40, 0).should eq [10, 30]
    end

    it "keeps minimums and maximums" do
      Layout.lengths([Size.fill(max: 5), Size.fill], 40, 0).should eq [5, 35]
      Layout.lengths([Size.fill(min: 30), Size.fill], 40, 0).should eq [30, 10]
    end

    it "gives earlier parts their minimum first when there is too little room" do
      Layout.lengths([Size.fill(min: 8), Size.fill(min: 8)], 10, 0).should eq [8, 2]
      Layout.lengths([] of Size, 10).should be_empty
    end
  end

  describe ".resize" do
    it "moves one divider and leaves the other parts alone" do
      sizes = [Size.fill, Size.fill, Size.fill]
      resized = Layout.resize(sizes, [20, 20, 20], 0, 1, 26, 60) || fail "nothing changed"
      Layout.lengths(resized, 60, 0).should eq [26, 14, 20]
    end

    it "stops at the limits of both parts" do
      sizes = [Size.ratio(0.5), Size.fill(min: 5)]
      resized = Layout.resize(sizes, [20, 20], 0, 1, 100, 40) || fail "nothing changed"
      Layout.lengths(resized, 40, 0).should eq [35, 5]
    end

    it "returns nil when nothing changes" do
      Layout.resize([Size.fill, Size.fill], [20, 20], 0, 1, 20, 40).should be_nil
    end
  end

  it "cuts and pads a view to a size" do
    Layout.fit("abc\nd", 2, 3).should eq ["ab", "d ", "  "]
    Layout.fit("\e[1mab", 3, 1).should eq ["\e[1mab\e[0m "]
  end
end

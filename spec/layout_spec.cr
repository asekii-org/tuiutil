require "./spec_helper"

private alias Size = TUIUtil::Size
private alias Layout = TUIUtil::Layout
private alias Rect = TUIUtil::Rect

describe TUIUtil::Rect do
  it "contains its cells but not its right and bottom edge" do
    rect = TUIUtil::Rect.new(2, 1, 3, 2)
    rect.contains?(2, 1).should be_true
    rect.contains?(4, 2).should be_true
    rect.contains?(5, 1).should be_false
    rect.contains?(2, 3).should be_false
  end

  it "intersects and unites" do
    a, b = Rect.new(0, 0, 4, 4), Rect.new(2, 3, 5, 5)
    a.intersect(b).should eq Rect.new(2, 3, 2, 1)
    a.intersect(Rect.new(9, 9, 2, 2)).empty?.should be_true
    a.union(b).should eq Rect.new(0, 0, 7, 8)
    a.union(Rect.new(50, 50, 0, 3)).should eq a
  end

  it "moves, centers and clamps" do
    area = Rect.new(10, 10, 20, 10)
    area.translate(-3, 2).should eq Rect.new(7, 12, 20, 10)
    area.center(6, 4).should eq Rect.new(17, 13, 6, 4)
    area.center(50, 4).should eq Rect.new(10, 13, 20, 4)
    Rect.new(28, 0, 5, 3).clamp(area).should eq Rect.new(25, 10, 5, 3)
    Rect.new(0, 0, 99, 99).clamp(area).should eq area
  end

  describe "#anchor" do
    screen = Rect.new(0, 0, 40, 10)

    it "places a popup beside the rectangle" do
      button = Rect.new(10, 4, 6, 1)
      button.anchor(8, 3, screen).should eq Rect.new(10, 5, 8, 3)
      button.anchor(8, 3, screen, :above).should eq Rect.new(10, 1, 8, 3)
      button.anchor(8, 3, screen, :left).should eq Rect.new(2, 4, 8, 3)
      button.anchor(8, 3, screen, :right).should eq Rect.new(16, 4, 8, 3)
    end

    it "flips to the side with more room" do
      Rect.new(2, 9, 6, 1).anchor(10, 4, screen).should eq Rect.new(2, 5, 10, 4)
      Rect.new(1, 4, 6, 1).anchor(8, 3, screen, :left).should eq Rect.new(7, 4, 8, 3)
    end

    it "stays within the area" do
      Rect.new(36, 2, 4, 1).anchor(10, 3, screen).should eq Rect.new(30, 3, 10, 3)
      Rect.new(0, 5, 4, 1).anchor(99, 99, screen).should eq screen
    end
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

  describe ".split" do
    area = Rect.new(5, 2, 21, 9)

    it "places parts along the axis" do
      Layout.split(area, :row, [Size.cells(5), Size.fill]).should eq [Rect.new(5, 2, 5, 9), Rect.new(11, 2, 15, 9)]
      Layout.split(area, :column, [Size.cells(1), Size.fill], 0).should eq [Rect.new(5, 2, 21, 1), Rect.new(5, 3, 21, 8)]
      Layout.split(area, :row, [] of Size).should be_empty
    end

    it "leaves free cells where asked" do
      sizes = [Size.cells(4), Size.cells(4), Size.cells(4)]
      place = ->(justify : Layout::Justify) { Layout.split(area, :row, sizes, justify: justify).map { |r| {r.x, r.width} } }
      place.call(Layout::Justify::Stretch).should eq [{5, 4}, {10, 4}, {15, 11}]
      place.call(Layout::Justify::Start).should eq [{5, 4}, {10, 4}, {15, 4}]
      place.call(Layout::Justify::Center).should eq [{8, 4}, {13, 4}, {18, 4}]
      place.call(Layout::Justify::End).should eq [{12, 4}, {17, 4}, {22, 4}]
      place.call(Layout::Justify::Between).should eq [{5, 4}, {13, 4}, {22, 4}]
      Layout.split(area, :row, [Size.cells(4)], justify: :between).should eq [Rect.new(5, 2, 4, 9)]
    end

    it "keeps parts in order within the area" do
      random = Random.new(7)
      2000.times do
        sizes = Array.new(random.rand(1..5)) do
          min = random.rand(0..6)
          max = random.next_bool ? random.rand(0..12) : nil
          case random.rand(3)
          when 0 then Size.cells(random.rand(0..15), min: min, max: max)
          when 1 then Size.ratio(random.rand, min: min, max: max)
          else        Size.fill(random.rand(0..3).to_f, min: min, max: max)
          end
        end
        total, gap = random.rand(0..40), random.rand(0..3)
        Layout::Justify.each do |justify|
          rects = Layout.split(Rect.new(3, 0, total, 1), :row, sizes, gap, justify)
          rects.each { |r| (r.x >= 3 && r.width >= 0 && r.right <= 3 + total).should be_true }
          rects.each_cons_pair { |a, b| (a.right <= b.x).should be_true }
          rects.map(&.width).should eq Layout.lengths(sizes, total, gap) if justify.stretch?
        end
      end
    end
  end

  describe ".fits?" do
    it "needs fixed sizes whole, minimums and gaps" do
      sizes = [Size.cells(20), Size.fill(min: 40)]
      Layout.fits?(sizes, 61).should be_true
      Layout.fits?(sizes, 60).should be_false
      Layout.fits?(sizes, 60, 0).should be_true
      Layout.fits?([Size.cells(20, max: 5)], 5).should be_true
      Layout.fits?([Size.fill, Size.fill], 0).should be_false
      Layout.fits?([] of Size, 0).should be_true
    end

    it "sees a ratio take the cells of a later size" do
      Layout.fits?([Size.ratio(0.9), Size.cells(20)], 40, 0).should be_false
      Layout.fits?([Size.ratio(0.5), Size.cells(20)], 40, 0).should be_true
    end
  end

  describe ".tabs" do
    bar = Rect.new(2, 1, 10, 1)

    it "starts at the first tab while the active one fits" do
      Layout.tabs(bar, [4, 4, 4], 1).should eq [Rect.new(2, 1, 4, 1), Rect.new(7, 1, 4, 1), Rect.new(12, 1, 0, 1)]
      Layout.tabs(bar, [4, 9], nil).should eq [Rect.new(2, 1, 4, 1), Rect.new(7, 1, 5, 1)]
      Layout.tabs(bar, [] of Int32, nil).should be_empty
    end

    it "scrolls to the active tab" do
      Layout.tabs(bar, [4, 4, 4], 2).should eq [Rect.new(2, 1, 0, 1), Rect.new(2, 1, 4, 1), Rect.new(7, 1, 4, 1)]
      Layout.tabs(bar, [4, 30, 4], 1).map(&.width).should eq [0, 10, 0]
    end

    it "raises without a tab at the active place" do
      expect_raises(IndexError) { Layout.tabs(bar, [4], 1) }
      expect_raises(IndexError) { Layout.tabs(bar, [4], -1) }
    end

    it "keeps tabs in order within the area and the active one in view" do
      random = Random.new(7)
      2000.times do
        widths = Array.new(random.rand(1..8)) { random.rand(1..15) }
        width, gap, active = random.rand(1..40), random.rand(0..3), random.rand(widths.size)
        rects = Layout.tabs(Rect.new(3, 0, width, 1), widths, active, gap: gap)
        rects.each { |r| (r.x >= 3 && r.width >= 0 && r.right <= 3 + width).should be_true }
        rects.each_cons_pair { |a, b| (a.right <= b.x).should be_true }
        rects[active].width.should eq Math.min(widths[active], width)
      end
    end
  end

  describe ".stack" do
    area = Rect.new(1, 2, 20, 10)

    it "opens the body below the active title" do
      titles, body = Layout.stack(area, 3, 1) || fail "no room"
      titles.should eq [Rect.new(1, 2, 20, 1), Rect.new(1, 3, 20, 1), Rect.new(1, 11, 20, 1)]
      body.should eq Rect.new(1, 4, 20, 7)
    end

    it "shows only titles when none is active" do
      titles, body = Layout.stack(area, 2, nil) || fail "no room"
      titles.map(&.y).should eq [2, 3]
      body.should eq Rect.new(1, 4, 20, 0)
      Layout.stack(area, 0, nil).should eq({[] of Rect, Rect.new(1, 2, 20, 0)})
    end

    it "returns nil when the area is too low" do
      Layout.stack(area, 9, 0).should_not be_nil
      Layout.stack(area, 10, 0).should be_nil
      Layout.stack(area, 10, nil).should_not be_nil
      Layout.stack(area, 11, nil).should be_nil
    end

    it "raises without a title at the active place" do
      expect_raises(IndexError) { Layout.stack(area, 2, 2) }
    end
  end

  describe ".grid" do
    grid = Layout.grid(Rect.new(0, 0, 21, 11), [Size.fill, Size.fill], [Size.cells(3), Size.fill], row_gap: 1)

    it "crosses columns and rows" do
      grid.cell(0, 0).should eq Rect.new(0, 0, 10, 3)
      grid.cell(1, 1).should eq Rect.new(11, 4, 10, 7)
    end

    it "spans cells and the gaps between them" do
      grid.cell(0, 1, columns: 2).should eq Rect.new(0, 4, 21, 7)
      grid.cell(1, 0, rows: 2).should eq Rect.new(11, 0, 10, 11)
    end

    it "raises outside the grid" do
      expect_raises(IndexError) { grid.cell(1, 0, columns: 2) }
      expect_raises(IndexError) { grid.cell(-1, 0) }
    end
  end

  describe ".flow" do
    it "wraps items that don't fit" do
      Layout.flow(Rect.new(1, 1, 10, 1), [4, 5, 3, 20, 2]).should eq [
        Rect.new(1, 1, 4, 1), Rect.new(6, 1, 5, 1), Rect.new(1, 2, 3, 1), Rect.new(1, 3, 10, 1), Rect.new(1, 4, 2, 1),
      ]
    end

    it "keeps rows apart" do
      Layout.flow(Rect.new(0, 0, 4, 9), [4, 4], height: 3, row_gap: 1).map(&.y).should eq [0, 4]
    end
  end

  describe ".neighbour" do
    it "prefers the nearest edge, then the nearest middle" do
      rects = [Rect.new(0, 0, 10, 10), Rect.new(11, 0, 10, 3), Rect.new(11, 4, 10, 3), Rect.new(30, 0, 5, 10)]
      Layout.neighbour(rects, 0, :right).should eq 2
      Layout.neighbour(rects, 1, :below).should eq 2
      Layout.neighbour(rects, 3, :left).should eq 2
      Layout.neighbour(rects, 0, :left).should be_nil
    end

    it "passes over empty rectangles" do
      Layout.neighbour([Rect.new(0, 0, 2, 2), Rect.new(3, 0, 0, 2)], 0, :right).should be_nil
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

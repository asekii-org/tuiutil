require "./spec_helper"

private alias Button = TUIUtil::MouseMsg::Button

private def down(x : Int32, y : Int32 = 0, button : Button = Button::Left) : TUIUtil::MouseMsg
  TUIUtil::MouseMsg.new(button, x, y)
end

private def up(x : Int32, y : Int32 = 0) : TUIUtil::MouseMsg
  TUIUtil::MouseMsg.new(Button::Left, x, y, release: true)
end

private def moved(x : Int32, y : Int32 = 0, button : Button = Button::None) : TUIUtil::MouseMsg
  TUIUtil::MouseMsg.new(button, x, y, motion: true)
end

private def key(name : String) : TUIUtil::KeyMsg
  TUIUtil::KeyMsg.new(TUIUtil::Key.parse(name) || raise "unknown key #{name}")
end

describe TUIUtil::Regions do
  it "finds the part drawn last at a cell" do
    regions = TUIUtil::Regions(Symbol).new
    regions.add(:page, 0, 0, 10, 5)
    regions.add(:dialog, 2, 1, 3, 2)
    regions.at(2, 1).should eq :dialog
    regions.at(5, 1).should eq :page
    regions.at(4, 3).should eq :page
    regions.at(10, 0).should be_nil
    regions.at(down(2, 2)).should eq :dialog
    regions.clear
    regions.at(0, 0).should be_nil
  end

  it "returns the rectangle last added for a part" do
    regions = TUIUtil::Regions(Symbol).new
    regions.add(:page, 0, 0, 10, 5)
    regions.add(:page, TUIUtil::Rect.new(1, 1, 2, 2))
    regions.rect(:page).should eq TUIUtil::Rect.new(1, 1, 2, 2)
    regions.rect(:dialog).should be_nil
  end
end

describe TUIUtil::Press do
  it "clicks on release over the pressed target" do
    press = TUIUtil::Press(Symbol).new
    press.handle(down(1), :save).pressed?.should be_true
    press.pressed.should eq :save
    press.handle(moved(2, button: Button::Left), :save).ignored?.should be_true
    press.handle(up(2), :save).clicked?.should be_true
    press.pressed.should be_nil
    press.handle(up(2), :save).ignored?.should be_true
  end

  it "cancels off the target and with another button" do
    press = TUIUtil::Press(Symbol).new
    press.handle(down(1), :save)
    press.handle(up(9), nil).cancelled?.should be_true
    press.handle(down(1), :save)
    press.handle(down(1, button: Button::Right), :save).cancelled?.should be_true
    press.handle(up(1), :save).ignored?.should be_true
    press.handle(down(1), nil).ignored?.should be_true
  end

  it "counts quick presses" do
    press = TUIUtil::Press(Int32).new
    counts = Array.new(4) do
      press.handle(down(1), 0)
      press.handle(up(1), 0)
      press.count
    end
    counts.should eq [1, 2, 3, 1]
  end
end

describe TUIUtil::Hover do
  it "tells when the pointer enters and leaves" do
    hover = TUIUtil::Hover(Int32).new
    hover.handle(moved(0), 1).entered?.should be_true
    hover.handle(moved(1), 1).ignored?.should be_true
    hover.handle(moved(2), 2).entered?.should be_true
    hover.handle(moved(3, button: Button::Left), nil).ignored?.should be_true
    hover.target.should eq 2
    hover.handle(moved(3), nil).left?.should be_true
    hover.target.should be_nil
  end
end

describe TUIUtil::Drag do
  it "follows a target from press to drop" do
    drag = TUIUtil::Drag(Symbol).new
    drag.handle(down(1, 1), :divider).ignored?.should be_true
    drag.handle(moved(1, 1, Button::Left), :divider).ignored?.should be_true
    drag.handle(moved(3, 1, Button::Left), nil).started?.should be_true
    drag.handle(moved(4, 2, Button::Left), nil).moved?.should be_true
    drag.delta.should eq({3, 1})
    drag.handle(up(5, 2), nil).dropped?.should be_true
    drag.source.should eq :divider
    drag.delta.should eq({4, 1})
    drag.dragging?.should be_false
  end

  it "is no drag without a move or a target" do
    drag = TUIUtil::Drag(Symbol).new
    drag.handle(down(1), :divider)
    drag.handle(up(1), :divider).ignored?.should be_true
    drag.handle(down(1), nil)
    drag.handle(moved(2, button: Button::Left), nil).ignored?.should be_true
  end

  it "tells what the pointer is over" do
    drag = TUIUtil::Drag(Symbol).new
    drag.handle(down(1), :card)
    drag.over.should be_nil
    drag.handle(moved(2, button: Button::Left), :list)
    drag.over.should eq :list
    drag.handle(moved(3, button: Button::Left), nil)
    drag.over.should be_nil
    drag.handle(up(4), :bin).dropped?.should be_true
    drag.over.should eq :bin
    drag.source.should eq :card
    drag.handle(down(1), :card)
    drag.over.should be_nil
  end

  it "forgets what the pointer is over when cancelled" do
    drag = TUIUtil::Drag(Symbol).new
    drag.handle(down(1), :card)
    drag.handle(moved(2, button: Button::Left), :list)
    drag.cancel.should be_true
    drag.over.should be_nil
  end

  it "cancels when the release got lost" do
    drag = TUIUtil::Drag(Symbol).new
    drag.handle(down(1), :divider)
    drag.handle(moved(2, button: Button::Left), nil)
    drag.handle(moved(3), nil).cancelled?.should be_true
    drag.cancel.should be_false
  end
end

describe TUIUtil::Focus do
  it "goes around the items" do
    focus = TUIUtil::Focus.new([:a, :b, :c])
    focus.current.should eq :a
    focus.handle(key("shift+tab")).moved?.should be_true
    focus.current?(:c).should be_true
    focus.handle(key("tab")).moved?.should be_true
    focus.current.should eq :a
    focus.handle(key("x")).ignored?.should be_true
    focus.blur
    focus.previous
    focus.current.should eq :c
  end

  it "keeps the focus on its item when the items change" do
    focus = TUIUtil::Focus.new([:a, :b, :c])
    focus.focus(:b).should be_true
    focus.items = [:b, :d]
    focus.current.should eq :b
    focus.items = [:d]
    focus.current.should be_nil
    focus.focus(:a).should be_false
    focus.next.moved?.should be_true
    focus.next.stayed?.should be_true
    TUIUtil::Focus.new([] of Symbol).next.stayed?.should be_true
  end

  it "stays in a trap until its release" do
    focus = TUIUtil::Focus.new([:a, :b])
    focus.next
    focus.trap([:ok, :cancel])
    focus.next
    focus.next
    focus.current.should eq :ok
    focus.release.should be_true
    focus.current.should eq :b
    focus.release.should be_false
  end

  it "moves to the nearest item on a side" do
    regions = TUIUtil::Regions(Symbol).new
    regions.add(:list, 0, 0, 10, 10)
    regions.add(:scrollbar, 10, 0, 1, 10)
    regions.add(:page, 11, 0, 20, 10)
    focus = TUIUtil::Focus.new([:list, :page, :hidden])
    focus.move(:right) { |item| regions.rect(item) }.moved?.should be_true
    focus.current.should eq :page
    focus.move(:right) { |item| regions.rect(item) }.stayed?.should be_true
    focus.trap([:page])
    focus.move(:left) { |item| regions.rect(item) }.stayed?.should be_true
    focus.blur
    focus.move(:left) { |item| regions.rect(item) }.stayed?.should be_true
  end
end

describe TUIUtil::Selection do
  it "stops at the ends" do
    selection = TUIUtil::Selection.new(3)
    selection.handle(key("up")).stayed?.should be_true
    selection.handle(key("down")).moved?.should be_true
    selection.move(Int32::MAX).moved?.should be_true
    selection.cursor.should eq 2
    selection.handle(key("home")).moved?.should be_true
    selection.handle(key("space")).ignored?.should be_true
    selection.cursor.should eq 0
  end

  it "wraps single steps only" do
    selection = TUIUtil::Selection.new(3, wrap: true)
    selection.move(-1)
    selection.cursor.should eq 2
    selection.move(5).stayed?.should be_true
    selection.move(1)
    selection.cursor.should eq 0
  end

  it "passes over disabled items" do
    selection = TUIUtil::Selection.new(5) { |index| index.in?(1, 3) }
    selection.cursor.should eq 1
    selection.move(1)
    selection.cursor.should eq 3
    selection.move(1).stayed?.should be_true
    selection.move_to(0)
    selection.cursor.should eq 1
    selection.toggle(0).stayed?.should be_true
    TUIUtil::Selection.new(3) { false }.cursor.should be_nil
  end

  it "keeps the cursor and the marks in a list that changes" do
    selection = TUIUtil::Selection.new(5, limit: Int32::MAX)
    selection.mark_all
    selection.last
    selection.size = 2
    selection.cursor.should eq 1
    selection.marked.should eq [0, 1]
    selection.size = 0
    selection.cursor.should be_nil
    selection.move(1).stayed?.should be_true
    selection.size = 3
    selection.cursor.should eq 0
  end

  it "moves by pages once their size is set" do
    selection = TUIUtil::Selection.new(10, wrap: true)
    selection.handle(key("pgdown")).ignored?.should be_true
    selection.page = 4
    selection.handle(key("pgdown")).moved?.should be_true
    selection.cursor.should eq 4
    selection.handle(key("pgdown"))
    selection.handle(key("pgdown")).moved?.should be_true
    selection.cursor.should eq 9
    selection.handle(key("pgdown")).stayed?.should be_true
    selection.handle(key("pgup"))
    selection.cursor.should eq 5
    selection.handle(key("shift+pgup")).ignored?.should be_true
  end

  it "marks a range with shift and takes it back" do
    selection = TUIUtil::Selection.new(8, wrap: true, limit: Int32::MAX)
    selection.toggle(3)
    selection.move_to(1)
    3.times { selection.handle(key("shift+down")).moved?.should be_true }
    selection.marked.should eq [1, 2, 3, 4]
    2.times { selection.handle(key("shift+up")) }
    selection.marked.should eq [1, 2, 3]
    selection.handle(key("shift+home"))
    selection.marked.should eq [0, 1, 3]
    selection.handle(key("shift+up")).stayed?.should be_true
    selection.cursor.should eq 0
    selection.handle(key("shift+end"))
    selection.marked.should eq (1..7).to_a
    selection.handle(key("home"))
    selection.handle(key("shift+down"))
    selection.marked.should eq (0..7).to_a
  end

  it "extends a range to a click and starts another after a move" do
    selection = TUIUtil::Selection.new(9, limit: Int32::MAX)
    selection.move_to(4)
    selection.extend_to(6).moved?.should be_true
    selection.extend_to(2)
    selection.marked.should eq [2, 3, 4]
    selection.move_to(7)
    selection.extend_to(8)
    selection.marked.should eq [2, 3, 4, 7, 8]
    selection.clear
    selection.extend_to(8).toggled?.should be_true
    selection.extend_to(8).stayed?.should be_true
    selection.marked.should eq [8]
  end

  it "passes over disabled items in a range and keeps to the limit" do
    selection = TUIUtil::Selection.new(6, limit: 2) { |index| index != 1 }
    selection.handle(key("shift+down"))
    selection.cursor.should eq 2
    selection.handle(key("shift+end"))
    selection.cursor.should eq 5
    selection.marked.should eq [0, 2]
    one = TUIUtil::Selection.new(3, limit: 1)
    one.handle(key("shift+down")).ignored?.should be_true
    one.extend_to(2).stayed?.should be_true
    one.cursor.should eq 0
    TUIUtil::Selection.new(0, limit: 5).extend_to(3).stayed?.should be_true
  end

  it "marks up to the limit" do
    many = TUIUtil::Selection.new(4, limit: 2)
    many.handle(key("space")).toggled?.should be_true
    many.toggle(2)
    many.toggle(3).stayed?.should be_true
    many.toggle(0).toggled?.should be_true
    many.marked.should eq [2]
    one = TUIUtil::Selection.new(4, limit: 1)
    one.toggle(0)
    one.toggle(3).toggled?.should be_true
    one.marked.should eq [3]
    TUIUtil::Selection.new(4).toggle.stayed?.should be_true
  end
end

describe TUIUtil::Scroll do
  it "stays within the content" do
    scroll = TUIUtil::Scroll.new(10, 4)
    scroll.handle(down(0, button: Button::WheelUp)).stayed?.should be_true
    scroll.handle(down(0, button: Button::WheelDown)).scrolled?.should be_true
    scroll.offset.should eq 3
    scroll.handle(key("pgdown"))
    scroll.offset.should eq 6
    scroll.at_bottom?.should be_true
    scroll.range.should eq 6...10
    scroll.size = 5
    scroll.offset.should eq 1
    scroll.height = 9
    scroll.at_top?.should be_true
    scroll.range.should eq 0...5
  end

  it "shows a line with the least movement" do
    scroll = TUIUtil::Scroll.new(10, 4)
    scroll.show(3).stayed?.should be_true
    scroll.show(5)
    scroll.offset.should eq 2
    scroll.show(1)
    scroll.offset.should eq 1
  end

  it "sizes and places the thumb of a scrollbar" do
    scroll = TUIUtil::Scroll.new(100, 20)
    scroll.thumb(10).should eq({0, 2})
    scroll.to(1)
    scroll.thumb(10).should eq({1, 2})
    scroll.to(79)
    scroll.thumb(10).should eq({7, 2})
    scroll.to(80)
    scroll.thumb(10).should eq({8, 2})
    TUIUtil::Scroll.new(5, 20).thumb(10).should eq({0, 10})
    TUIUtil::Scroll.new(100, 99).thumb(10).should eq({0, 9})
    TUIUtil::Scroll.new(100, 20).thumb(0).should eq({0, 0})
  end

  it "puts the thumb where it is dragged" do
    {100, 1000, 21}.each do |size|
      scroll = TUIUtil::Scroll.new(size, 20)
      _, length = scroll.thumb(20)
      (0..20 - length).each do |start|
        scroll.to(scroll.offset_at(start, 20))
        scroll.thumb(20).should eq({start, length})
      end
      scroll.offset_at(-5, 20).should eq 0
      scroll.offset_at(99, 20).should eq scroll.limit
    end
    TUIUtil::Scroll.new(5, 20).offset_at(3, 20).should eq 0
  end
end

describe TUIUtil::Typeahead do
  it "filters by the typed characters" do
    typeahead = TUIUtil::Typeahead.new
    labels = ["Apple", "Banana", "Pear"]
    typeahead.filter(labels).should eq [0, 1, 2]
    typeahead.handle(key("space")).ignored?.should be_true
    typeahead.handle(key("esc")).ignored?.should be_true
    typeahead.handle(key("e")).changed?.should be_true
    typeahead.handle(key("a")).changed?.should be_true
    typeahead.filter(labels).should eq [2]
    typeahead.handle(key("backspace")).changed?.should be_true
    typeahead.filter(labels).should eq [0, 2]
    typeahead.handle(key("backspace")).cleared?.should be_true
  end

  it "jumps to a prefix and cycles on a repeated letter" do
    typeahead = TUIUtil::Typeahead.new
    labels = ["bar", "baz", "foo", "Bit"]
    typeahead.handle(key("b"))
    typeahead.jump(labels).should eq 0
    typeahead.jump(labels, 0).should eq 1
    typeahead.handle(key("b"))
    typeahead.jump(labels, 1).should eq 3
    typeahead.clear
    typeahead.handle(key("b"))
    typeahead.handle(key("i"))
    typeahead.jump(labels, 0).should eq 3
    typeahead.handle(key("x"))
    typeahead.jump(labels, 0).should be_nil
  end

  it "starts over after a pause" do
    typeahead = TUIUtil::Typeahead.new(pause: 5.milliseconds)
    typeahead.handle(key("a"))
    sleep 20.milliseconds
    typeahead.query.should eq ""
    typeahead.handle(key("b"))
    typeahead.query.should eq "b"
  end
end

describe TUIUtil::Keys do
  it "finds the action of a key or a sequence" do
    keys = TUIUtil::Keys(Symbol).new
    keys.bind(:down, "down", "j")
    keys.bind(:top, "home", "g g")
    keys.handle(key("j")).should eq :down
    keys.handle(key("g")).should be_nil
    keys.pending?.should be_true
    keys.handle(key("g")).should eq :top
    keys.pending?.should be_false
    keys.handle(key("g"))
    keys.handle(key("j")).should eq :down
    keys.handle(key("x")).should be_nil
    keys.pending?.should be_false
  end

  it "leaves out disabled actions" do
    keys = TUIUtil::Keys(Symbol).new
    keys.bind(:quit, "q", "esc", help: "quit")
    keys.bind(:save, "ctrl+s", help: "save", label: "^s")
    keys.bind(:secret, "x")
    keys.help.map { |help| {help.keys, help.text} }.should eq [{"q", "quit"}, {"^s", "save"}]
    keys.disable(:quit)
    keys.handle(key("q")).should be_nil
    keys.help.map(&.text).should eq ["save"]
    keys.enable(:quit)
    keys.handle(key("q")).should eq :quit
  end

  it "keeps an unfinished sequence when another action is enabled" do
    keys = TUIUtil::Keys(Symbol).new
    keys.bind(:top, "g g")
    keys.bind(:end, "g e")
    keys.disable(:end)
    keys.handle(key("g"))
    keys.enable(:end)
    keys.pending?.should be_true
    keys.handle(key("e")).should eq :end
  end

  it "swallows no keys for disabled sequences" do
    keys = TUIUtil::Keys(Symbol).new
    keys.disable(:top)
    keys.bind(:top, "g g")
    keys.handle(key("g")).should be_nil
    keys.pending?.should be_false
  end

  it "rejects unknown and clashing keys" do
    keys = TUIUtil::Keys(Symbol).new
    keys.bind(:top, "g g")
    expect_raises(ArgumentError, %(unknown key "ctrl+nope")) { keys.bind(:a, "ctrl+nope") }
    expect_raises(ArgumentError, "clash") { keys.bind(:a, "g") }
    expect_raises(ArgumentError, "clash") { keys.bind(:a, "g g x") }
    expect_raises(ArgumentError, "clash") { keys.bind(:a, "x", "x") }
    keys.bind(:end, "g e")
  end
end

describe TUIUtil::History do
  it "goes back and forth" do
    history = TUIUtil::History(String).new
    history.record("", "a")
    history.record("a", "b")
    history.record("b", "b")
    history.undo("b").should eq "a"
    history.undo("a").should eq ""
    history.undo("").should be_nil
    history.redo("").should eq "a"
    history.record("a", "c")
    history.redo?.should be_false
    history.undo("c").should eq "a"
  end

  it "joins the changes of a group that follow each other" do
    history = TUIUtil::History(String).new
    history.record("", "a", group: "type")
    history.record("a", "ab", group: "type")
    history.record("ab", "a", group: "delete")
    history.undo("a").should eq "ab"
    history.undo("ab").should eq ""
    history.undo?.should be_false
  end

  it "drops the oldest steps beyond the limit" do
    history = TUIUtil::History(Int32).new(limit: 2)
    4.times { |n| history.record(n, n + 1) }
    history.undo(4).should eq 3
    history.undo(3).should eq 2
    history.undo(2).should be_nil
  end
end

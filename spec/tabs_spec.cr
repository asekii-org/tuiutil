require "./spec_helper"

describe TUIUtil::Tabs do
  it "keeps the same tab active when others close" do
    tabs = TUIUtil::Tabs.new([:a, :b, :c])
    tabs.active.should eq :a
    tabs.activate(:b).should be_true
    tabs.close(:a).should be_true
    tabs.active.should eq :b
    tabs.index.should eq 0
    tabs.close(:c).should be_true
    tabs.active?(:b).should be_true
    tabs.close(:x).should be_false
  end

  it "activates a neighbour when the active tab closes" do
    tabs = TUIUtil::Tabs.new([:a, :b, :c])
    tabs.activate(:b)
    tabs.close(:b)
    tabs.active.should eq :c
    tabs.close(:c)
    tabs.active.should eq :a
    tabs.close(:a)
    tabs.active.should be_nil
    tabs.index.should be_nil
    tabs.next.should be_false
    tabs.open(:d)
    tabs.active.should eq :d
  end

  it "opens after the active tab, and each item once" do
    items = [:a, :b]
    tabs = TUIUtil::Tabs.new(items)
    tabs.open(:c)
    tabs.items.should eq [:a, :c, :b]
    tabs.active.should eq :c
    tabs.open(:b)
    tabs.items.should eq [:a, :c, :b]
    tabs.active.should eq :b
    items.should eq [:a, :b]
  end

  it "steps around the ends" do
    tabs = TUIUtil::Tabs.new([:a, :b])
    tabs.previous.should be_true
    tabs.active.should eq :b
    tabs.next.should be_true
    tabs.active.should eq :a
    TUIUtil::Tabs.new([:a]).next.should be_false
  end

  it "keeps the same tab active in every move" do
    items = [0, 1, 2, 3]
    items.each do |active|
      items.each do |item|
        (-1..4).each do |to|
          tabs = TUIUtil::Tabs.new(items)
          tabs.activate(active)
          tabs.move(item, to).should eq(to.clamp(0, 3) != item)
          tabs.active.should eq active
          tabs.items.index(item).should eq to.clamp(0, 3)
          tabs.items.sort.should eq items
        end
      end
    end
    TUIUtil::Tabs.new(items).move(9, 0).should be_false
  end
end

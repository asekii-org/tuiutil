require "./spec_helper"

private def ranked(query : String, *labels : String) : Array(String)
  TUIUtil::Fuzzy.filter(query, labels.to_a).map { |match| labels[match.index] }
end

private def marked(query : String, label : String) : String?
  match = TUIUtil::Fuzzy.match(query, label) || return
  label.chars.map_with_index { |char, index| match.positions.includes?(index) ? "[#{char}]" : char.to_s }.join
end

# The best score over all ways to match *word*, tried one by one.
private def best(word : String, label : String) : Int32?
  scores = [] of Int32
  (0...label.size).to_a.each_combination(word.size) do |places|
    next unless places.each_with_index.all? { |place, at| label[place] == word[at] }
    score = 0
    places.each_with_index do |place, at|
      bonus = place == 0 || label[place - 1] == '_' && label[place] != '_' ? 8 : 0
      score += 16
      if at == 0
        score += bonus * 2
      elsif place == places[at - 1] + 1
        score += Math.max(bonus, 9)
      else
        score += bonus - 3 - (place - places[at - 1] - 2)
      end
    end
    scores << score
  end
  scores.max?
end

describe TUIUtil::Fuzzy do
  it "matches characters in order, ignoring case" do
    ranked("ace", "abcde", "eca", "ACE", "ac").should eq ["ACE", "abcde"]
    TUIUtil::Fuzzy.match("x", "abc").should be_nil
    TUIUtil::Fuzzy.match("abcd", "abc").should be_nil
    TUIUtil::Fuzzy.match("a", "").should be_nil
  end

  it "marks the best characters, not the first" do
    marked("fb", "foo_fab_bar").should eq "foo_[f]ab_[b]ar"
    marked("bar", "b_a_bar").should eq "b_a_[b][a][r]"
    marked("sb", "getScrollBar").should eq "get[S]croll[B]ar"
    marked("v2", "vat_v2").should eq "vat_[v][2]"
  end

  it "ranks runs, word starts and short labels first" do
    ranked("sc", "disco", "src/cat", "scroll").first.should eq "scroll"
    ranked("scroll", "scroll_spec.cr", "scroll.cr").should eq ["scroll.cr", "scroll_spec.cr"]
    ranked("a", "ab", "ac", "ad").should eq ["ab", "ac", "ad"]
  end

  it "matches the words of a query in any order" do
    ranked("sty sr", "src/scroll.cr", "src/style.cr").should eq ["src/style.cr"]
    marked("b a", "ab").should eq "[a][b]"
    marked("ab ab", "ab").should eq "[a][b]"
  end

  it "keeps everything in order for an empty query" do
    ranked("", "bb", "a").should eq ["bb", "a"]
    ranked("  ", "bb", "a").should eq ["bb", "a"]
    TUIUtil::Fuzzy.match("", "").not_nil!.positions.should be_empty
  end

  it "gives character positions in text whose case changes its length" do
    match = TUIUtil::Fuzzy.match("é", "İİÉ").not_nil!
    match.positions.should eq [2]
  end

  it "finds the best score of all matches" do
    random = Random.new(7)
    300.times do
      label = String.build { |io| 9.times { io << "ab_".chars.sample(random) } }
      word = String.build { |io| random.rand(1..3).times { io << "ab".chars.sample(random) } }
      match = TUIUtil::Fuzzy.match(word, label)
      match.try(&.score).should eq best(word, label)
      next unless match
      match.positions.should eq match.positions.sort.uniq
      match.positions.map { |place| label[place] }.join.should eq word
    end
  end
end

describe "TUIUtil::Typeahead#rank" do
  it "ranks labels by the query typed" do
    typeahead = TUIUtil::Typeahead.new
    labels = ["disco", "scroll"]
    typeahead.rank(labels).map(&.index).should eq [0, 1]
    "sc".each_char { |char| typeahead.handle(TUIUtil::KeyMsg.new(TUIUtil::Key.parse(char.to_s).not_nil!)) }
    typeahead.rank(labels).map(&.index).should eq [1, 0]
  end
end

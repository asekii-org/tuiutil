module TUIUtil
  # Finds labels that hold the characters of a query in order, with others between them, and ranks them.
  #
  # Runs of characters and starts of words rank higher, as do shorter labels. Words of the query match each on
  # their own, in any order. Matching ignores case.
  #
  # ```
  # files = ["src/scroll.cr", "spec/style_spec.cr", "src/style.cr"]
  # matches = TUIUtil::Fuzzy.filter("scr sty", files)
  # files[matches.first.index] # => "src/style.cr"
  # matches.first.positions    # the characters to highlight
  # ```
  module Fuzzy
    # Returns a label that matches: its place in the list, how well it matches (higher is better) and the indexes of
    # its characters that do, in order.
    record Match, index : Int32, score : Int32, positions : Array(Int32)

    # Returns the match of *query* in *label*, nil when it has none. An empty query matches everything.
    def self.match(query : String, label : String) : Match?
      Matcher.new(query).match(label, 0)
    end

    # Returns the *labels* that match *query*, the best first and equal ones in list order; all when it is empty.
    def self.filter(query : String, labels : Indexable(String)) : Array(Match)
      matcher = Matcher.new(query)
      found = [] of {Match, Int32}
      labels.each_with_index do |label, index|
        matcher.match(label, index).try { |match| found << {match, matcher.empty? ? 0 : label.size} }
      end
      found.sort_by! { |(match, size)| {-match.score, size, match.index} }
      found.map(&.first)
    end

    # Matches one query against many labels, reusing its tables.
    private class Matcher
      MATCH = 16
      # The first character left out between two matched ones, and each further one.
      GAP_START  = -3
      GAP_EXTEND = -1
      # A character after a separator, a capital or digit after another kind, and one next to the matched one before.
      WORD_START  = 8
      HUMP        = 7
      CONSECUTIVE = 9
      # How much more the start of a word counts for the first character of a query word.
      FIRST = 2
      # Low enough to lose against any score, high enough not to overflow.
      NONE = Int32::MIN // 2

      @words : Array(Array(Char))
      @label = [] of Char
      @lower = [] of Char
      @bonus = [] of Int32
      # For each query character and label character, the best score of a match that ends there.
      @scores = [] of Int32
      # Where the query character before it matched in that best match.
      @from = [] of Int32

      def initialize(query : String)
        @words = query.split.map(&.chars.map(&.downcase))
      end

      def empty? : Bool
        @words.empty?
      end

      def match(label : String, index : Int32) : Match?
        return Match.new(index, 0, [] of Int32) if empty?
        load(label)
        return unless @words.all? { |word| holds?(word) }
        rate
        score = 0
        positions = [] of Int32
        @words.each { |word| score += align(word, positions) }
        # Words may match the same characters.
        Match.new(index, score, @words.size > 1 ? positions.uniq!.sort! : positions)
      end

      private def load(label : String) : Nil
        @label.clear
        @lower.clear
        label.each_char do |char|
          @label << char
          @lower << char.downcase
        end
      end

      private def holds?(word : Array(Char)) : Bool
        at = 0
        @lower.each do |char|
          at += 1 if char == word.unsafe_fetch(at)
          return true if at == word.size
        end
        false
      end

      # Finds the best match of *word*, adds its positions and returns its score. The label must hold the word.
      private def align(word : Array(Char), positions : Array(Int32)) : Int32
        width = @lower.size
        fit(@scores, word.size * width)
        fit(@from, word.size * width)
        word.each_with_index do |char, row|
          base = row * width
          # The best match of the characters before that leaves a gap, less the gap so far, and where it ends.
          gapped = NONE
          gapped_at = -1
          width.times do |col|
            if row > 0 && col >= 2
              opened = @scores[base - width + col - 2] + GAP_START
              gapped += GAP_EXTEND
              if opened > gapped
                gapped = opened
                gapped_at = col - 2
              end
            end
            best = NONE
            from = -1
            if @lower.unsafe_fetch(col) == char
              bonus = @bonus.unsafe_fetch(col)
              if row == 0
                best = MATCH + bonus * FIRST
              elsif col > 0
                best = gapped + MATCH + bonus if gapped > NONE // 2
                from = gapped_at
                beside = @scores[base - width + col - 1]
                if beside > NONE // 2 && beside + MATCH + Math.max(bonus, CONSECUTIVE) >= best
                  best = beside + MATCH + Math.max(bonus, CONSECUTIVE)
                  from = col - 1
                end
              end
            end
            @scores[base + col] = best
            @from[base + col] = from
          end
        end
        trace(word.size, width, positions)
      end

      private def trace(rows : Int32, width : Int32, positions : Array(Int32)) : Int32
        base = (rows - 1) * width
        col = 0
        width.times { |at| col = at if @scores[base + at] > @scores[base + col] }
        score = @scores[base + col]
        first = positions.size
        (rows - 1).downto(0) do |row|
          positions << col
          col = @from[row * width + col]
        end
        positions[first..].reverse!.each_with_index { |position, at| positions[first + at] = position }
        score
      end

      # Works out what each character of the label is worth as the start of a word.
      private def rate : Nil
        @bonus.clear
        before = nil
        @label.each do |char|
          @bonus << if before.nil? || (!before.alphanumeric? && char.alphanumeric?)
            WORD_START
          elsif (before.lowercase? && char.uppercase?) || (!before.number? && char.number?)
            HUMP
          else
            0
          end
          before = char
        end
      end

      private def fit(table : Array(Int32), size : Int32) : Nil
        table.concat(Array.new(size - table.size, 0)) if table.size < size
      end
    end
  end
end

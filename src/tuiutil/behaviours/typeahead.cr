module TUIUtil
  # Collects typed characters into a query that filters a list or jumps in it.
  #
  # Matching ignores case.
  class Typeahead
    enum Result
      # The message does not change the query.
      Ignored
      # The query changed.
      Changed
      # The query is empty again.
      Cleared
    end

    @query = ""
    @typed_at : Time::Instant? = nil

    # Starts a new query with the first character typed after a *pause*, if one is given.
    def initialize(*, @pause : Time::Span? = nil)
    end

    # Returns the characters typed so far.
    def query : String
      expired? ? "" : @query
    end

    # Adds typed characters; backspace removes the last and esc all.
    #
    # Space, backspace and esc are ignored while the query is empty, so they can have another use.
    def handle(msg : Msg) : Result
      return Result::Ignored unless msg.is_a?(KeyMsg)
      current = query
      if char = msg.key.char?
        return Result::Ignored if char == ' ' && current.empty?
        return change(current + char)
      end
      return Result::Ignored if current.empty?
      case msg.key.to_s
      when "backspace" then change(current.rchop)
      when "esc"       then change("")
      else                  Result::Ignored
      end
    end

    # Empties the query.
    def clear : Nil
      change("")
    end

    # Returns the indexes of the *labels* that contain the query; all when it is empty.
    def filter(labels : Indexable(String)) : Array(Int32)
      wanted = query.downcase
      (0...labels.size).select { |index| labels[index].downcase.includes?(wanted) }
    end

    # Returns the *labels* that hold the characters of the query in order, the best match first, as
    # `Fuzzy.filter` ranks them; all when it is empty.
    def rank(labels : Indexable(String)) : Array(Fuzzy::Match)
      Fuzzy.filter(query, labels)
    end

    # Returns the index of the label to jump to from index *from*, or nil when none starts with the query.
    #
    # Typing one letter again and again goes through the labels that start with it.
    def jump(labels : Indexable(String), from : Int32? = nil) : Int32?
      wanted = query.downcase
      return nil if wanted.empty?
      # A longer query may still fit the label the first letter led to.
      start = from ? (wanted.size == 1 ? from + 1 : from) : 0
      if found = prefixed(labels, wanted, start)
        return found
      end
      letter = wanted[0]
      return nil unless wanted.size > 1 && wanted.each_char.all?(letter)
      prefixed(labels, letter.to_s, from ? from + 1 : 0)
    end

    private def change(query : String) : Result
      @query = query
      @typed_at = Time.instant
      query.empty? ? Result::Cleared : Result::Changed
    end

    private def expired? : Bool
      pause = @pause
      typed_at = @typed_at
      !pause.nil? && !typed_at.nil? && Time.instant - typed_at > pause
    end

    private def prefixed(labels : Indexable(String), prefix : String, start : Int32) : Int32?
      labels.size.times do |n|
        index = (start + n) % labels.size
        return index if labels[index].downcase.starts_with?(prefix)
      end
      nil
    end
  end
end

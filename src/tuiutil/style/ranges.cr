module TUIUtil
  # Returns *text* with each cell range `{start, stop, style}` of *ranges* rendered in its style.
  #
  # Ranges count terminal cells, must be sorted and must not overlap.
  def self.style_ranges(text : String, ranges : Enumerable({Int32, Int32, Style})) : String
    return text if ranges.empty?
    stripped = Ansi.strip(text)
    last = 0
    String.build do |io|
      ranges.each do |(start, stop, style)|
        io << Ansi.cut(text, last, start) if start > last
        io << style.render(Ansi.cut(stripped, start, stop))
        last = stop
      end
      io << Ansi.truncate_left(text, last)
    end
  end
end

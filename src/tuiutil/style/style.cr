module TUIUtil
  # Where a block sits along an axis: 0.0 is left or top, 1.0 right or bottom.
  alias Position = Float64

  module Pos
    TOP    = 0.0
    BOTTOM = 1.0
    CENTER = 0.5
    LEFT   = 0.0
    RIGHT  = 1.0

    # The positions an alignment accepts by name; unknown names map to `LEFT`.
    NAMED = {
      "center" => CENTER,
      "left"   => LEFT,
      "top"    => TOP,
      "bottom" => BOTTOM,
      "right"  => RIGHT,
    }

    def self.clamp(p : Position) : Float64
      p.clamp(0.0, 1.0)
    end
  end

  # A text style: colors, attributes, size, alignment, padding, border and margin.
  #
  # Setters return a modified copy, so a style can be shared and extended:
  #
  # ```
  # base = TUIUtil::Style.new.bold
  # title = base.foreground(TUIUtil::Color.indexed(212)).padding(0, 1)
  # title.render("hi")
  # ```
  struct Style
    TAB_WIDTH_DEFAULT = 4

    macro prop(name, type)
      @{{name.id}} : {{type}}? = nil

      # Returns a copy with `{{name.id}}` set to *value*.
      def {{name.id}}(value : {{type}}) : Style
        copy = self
        copy.assign_{{name.id}}(value)
        copy
      end

      # Returns a copy with `{{name.id}}` unset.
      def unset_{{name.id}} : Style
        copy = self
        copy.assign_{{name.id}}(nil)
        copy
      end

      protected def assign_{{name.id}}(value : {{type}}?) : Nil
        @{{name.id}} = value
      end

      protected def raw_{{name.id}} : {{type}}?
        @{{name.id}}
      end
    end

    macro flag(*names)
      {% for name in names %}
        prop {{name.id}}, Bool

        # Returns a copy with `{{name.id}}` on, or off when *value* is false.
        def {{name.id}} : Style
          {{name.id}}(true)
        end

        def {{name.id}}? : Bool
          @{{name.id}} || false
        end
      {% end %}
    end

    macro number(*names)
      {% for name in names %}
        prop {{name.id}}, Int32

        def {{name.id}} : Int32
          @{{name.id}} || 0
        end
      {% end %}
    end

    macro color(*names)
      {% for name in names %}
        prop {{name.id}}, Color

        # Returns a copy with `{{name.id}}` parsed from *value* (see `Color.parse?`); an invalid value unsets it.
        def {{name.id}}(value : String) : Style
          copy = self
          copy.assign_{{name.id}}(Color.parse?(value))
          copy
        end

        def {{name.id}} : Color?
          @{{name.id}}
        end
      {% end %}
    end

    flag bold, italic, underline, reverse, blink, faint, strikethrough, inline
    flag border_top, border_right, border_bottom, border_left
    prop color_whitespace, Bool
    prop underline_spaces, Bool
    prop strikethrough_spaces, Bool
    color foreground, background, underline_color, margin_background
    color border_top_foreground, border_right_foreground, border_bottom_foreground, border_left_foreground
    color border_top_background, border_right_background, border_bottom_background, border_left_background
    number width, height, max_width, max_height
    number padding_top, padding_right, padding_bottom, padding_left
    number margin_top, margin_right, margin_bottom, margin_left
    prop tab_width, Int32
    prop align_horizontal, Position
    prop align_vertical, Position
    prop border_style, Border
    prop transform, Proc(String, String)

    def tab_width : Int32
      @tab_width || TAB_WIDTH_DEFAULT
    end

    def align_horizontal : Position
      @align_horizontal || Pos::LEFT
    end

    def align_vertical : Position
      @align_vertical || Pos::TOP
    end

    def border_style : Border
      @border_style || Border::NONE
    end

    # Returns a copy aligned horizontally at *h* and, when given, vertically at *v*.
    def align(h : Position, v : Position? = nil) : Style
      s = align_horizontal(h)
      v ? s.align_vertical(v) : s
    end

    # Returns a copy with padding given CSS-style: 1, 2, 3 or 4 values.
    def padding(*values : Int32) : Style
      t, r, b, l = Style.expand(values)
      padding_top(t).padding_right(r).padding_bottom(b).padding_left(l)
    end

    # Returns a copy with margins given CSS-style: 1, 2, 3 or 4 values.
    def margin(*values : Int32) : Style
      t, r, b, l = Style.expand(values)
      margin_top(t).margin_right(r).margin_bottom(b).margin_left(l)
    end

    # Returns a copy with *border* drawn on the given sides; all sides when none are given.
    def border(border : Border) : Style
      border(border, true)
    end

    # :ditto:
    def border(border : Border, *sides : Bool) : Style
      t, r, b, l = Style.expand(sides)
      border_style(border).border_top(t).border_right(r).border_bottom(b).border_left(l)
    end

    # Returns a copy with every border side colored *color*.
    def border_foreground(color : Color | String) : Style
      border_top_foreground(color).border_right_foreground(color).border_bottom_foreground(color).border_left_foreground(color)
    end

    # Returns a copy with every border side's background colored *color*.
    def border_background(color : Color | String) : Style
      border_top_background(color).border_right_background(color).border_bottom_background(color).border_left_background(color)
    end

    # The width of the space on the sides of a box, in the order of CSS: all sides, `{vertical, horizontal}` or
    # `{top, right, bottom, left}`.
    alias Spacing = Int32 | {Int32, Int32} | {Int32, Int32, Int32, Int32}

    # Returns a copy with the given fields changed and the others kept. Raises `ArgumentError` when *border* or *align*
    # is an unknown name.
    #
    # ```
    # Style.new.bold.merge(foreground: "212", border: :rounded, padding: {0, 1})
    # ```
    def merge(*, foreground : Color | String | Nil = nil, background : Color | String | Nil = nil,
              border : Border | String | Symbol | Nil = nil,
              border_foreground : Color | String | Nil = nil, border_background : Color | String | Nil = nil,
              align : Position | String | Symbol | Nil = nil, width : Int32? = nil, height : Int32? = nil,
              margin : Spacing? = nil, padding : Spacing? = nil,
              bold : Bool? = nil, faint : Bool? = nil, italic : Bool? = nil,
              strikethrough : Bool? = nil, underline : Bool? = nil) : Style
      style = self
      style = style.foreground(foreground) if foreground
      style = style.background(background) if background
      style = style.border(border.is_a?(Border) ? border : Style.named(Border::NAMED, border, "border")) if border
      style = style.border_foreground(border_foreground) if border_foreground
      style = style.border_background(border_background) if border_background
      style = style.align(align.is_a?(Position) ? align : Style.named(Pos::NAMED, align, "alignment")) if align
      style = style.width(width) if width
      style = style.height(height) if height
      style = style.margin(*Style.sides(margin)) if margin
      style = style.padding(*Style.sides(padding)) if padding
      style = style.bold(bold) unless bold.nil?
      style = style.faint(faint) unless faint.nil?
      style = style.italic(italic) unless italic.nil?
      style = style.strikethrough(strikethrough) unless strikethrough.nil?
      style = style.underline(underline) unless underline.nil?
      style
    end

    # :nodoc:
    def self.sides(spacing : Spacing) : {Int32, Int32, Int32, Int32}
      case spacing
      in Int32                             then {spacing, spacing, spacing, spacing}
      in Tuple(Int32, Int32)               then {spacing[0], spacing[1], spacing[0], spacing[1]}
      in Tuple(Int32, Int32, Int32, Int32) then spacing
      end
    end

    protected def self.named(names, name : String | Symbol, what : String)
      names[name.to_s]? || raise ArgumentError.new("unknown #{what} '#{name}', expected one of #{names.keys.join(", ")}")
    end

    protected def self.expand(values : Tuple(*T)) forall T
      a = values.to_a
      case a.size
      when 1 then {a[0], a[0], a[0], a[0]}
      when 2 then {a[0], a[1], a[0], a[1]}
      when 3 then {a[0], a[1], a[2], a[1]}
      else        {a[0], a[1], a[2], a[3]}
      end
    end

    # Returns a copy where every property unset here takes its value from *other*;
    # margins and padding are not inherited.
    def inherit(other : Style) : Style
      s = self
      if (bg = other.raw_background) && s.raw_margin_background.nil? && other.raw_margin_background.nil?
        s.assign_margin_background(bg)
      end
      {% for ivar in @type.instance_vars %}
        {% unless ivar.name.starts_with?("padding_") || %w(margin_top margin_right margin_bottom margin_left).includes?(ivar.name.stringify) %}
          s.assign_{{ivar.name}}(other.raw_{{ivar.name}}) if s.raw_{{ivar.name}}.nil?
        {% end %}
      {% end %}
      s
    end

    def border_top_size : Int32
      border_side?(@border_top) ? border_style.top_size : 0
    end

    def border_right_size : Int32
      border_side?(@border_right) ? border_style.right_size : 0
    end

    def border_bottom_size : Int32
      border_side?(@border_bottom) ? border_style.bottom_size : 0
    end

    def border_left_size : Int32
      border_side?(@border_left) ? border_style.left_size : 0
    end

    def horizontal_border_size : Int32
      border_left_size + border_right_size
    end

    def vertical_border_size : Int32
      border_top_size + border_bottom_size
    end

    def horizontal_padding : Int32
      padding_left + padding_right
    end

    def vertical_padding : Int32
      padding_top + padding_bottom
    end

    def horizontal_margins : Int32
      margin_left + margin_right
    end

    def vertical_margins : Int32
      margin_top + margin_bottom
    end

    # Returns the cells margin, border and padding take left of the content.
    def frame_left : Int32
      margin_left + border_left_size + padding_left
    end

    # Returns the rows margin, border and padding take above the content.
    def frame_top : Int32
      margin_top + border_top_size + padding_top
    end

    # Returns the cells padding, border and margin add to the width.
    def horizontal_frame_size : Int32
      horizontal_margins + horizontal_padding + horizontal_border_size
    end

    # Returns the lines padding, border and margin add to the height.
    def vertical_frame_size : Int32
      vertical_margins + vertical_padding + vertical_border_size
    end

    private def border_side?(side : Bool?) : Bool
      side || border_without_sides?
    end

    private def border_without_sides? : Bool
      !border_style.none? && @border_top.nil? && @border_right.nil? && @border_bottom.nil? && @border_left.nil?
    end

    private def anything_set? : Bool
      {% for ivar in @type.instance_vars %}
        return true unless @{{ivar.id}}.nil?
      {% end %}
      false
    end

    # Returns *strs* joined with spaces and rendered in this style.
    def render(*strs : String) : String
      render_text(strs.join(' '))
    end

    # :ditto:
    def render(strs : Enumerable(String)) : String
      render_text(strs.join(' '))
    end

    # Returns *text* on one line as a title with round ends, two cells wider than the text, or "" for an empty text.
    #
    # It is filled with the background of this style, or else with its foreground. The ends are the powerline symbols
    # U+E0B6 and U+E0B4, which the terminal's font must have.
    #
    # ```
    # TUIUtil::Style.new.foreground("212").pill("main")
    # ```
    def pill(text : String) : String
      return "" if text.empty?
      text = text.tr("\r\n", "  ")
      if fill = background
        ends = Style.new.foreground(fill)
        body = self
      else
        ends = Style.new
        if fill = foreground
          ends = ends.foreground(fill)
        end
        # Swapped colors put the text in the terminal's own background color, which fits light and dark ones.
        body = reverse(true)
      end
      "#{ends.render("\u{e0b6}")}#{body.render(text)}#{ends.render("\u{e0b4}")}"
    end

    # :nodoc:
    # Whether *text* starts with the round end of a `#pill`, which a line may touch.
    def self.pill_start?(text : String) : Bool
      Ansi.strip(text).starts_with?('\u{e0b6}')
    end

    # :nodoc:
    # Whether *text* ends with the round end of a `#pill`, which a line may touch.
    def self.pill_end?(text : String) : Bool
      Ansi.strip(text).ends_with?('\u{e0b4}')
    end

    private def render_text(str : String) : String
      str = @transform.try(&.call(str)) || str
      return convert_tabs(str) unless anything_set?

      te = [] of String
      te_space = [] of String
      te_ws = [] of String

      underline = underline?
      strikethrough = strikethrough?
      reverse = reverse?
      color_ws = @color_whitespace != false
      underline_spaces = (@underline_spaces == true) || (underline && @underline_spaces != false)
      strike_spaces = (@strikethrough_spaces == true) || (strikethrough && @strikethrough_spaces != false)
      use_space_styler = underline || strikethrough || underline_spaces || strike_spaces

      te << "1" if bold?
      te << "3" if italic?
      te << "4" if underline
      if reverse
        te_ws << "7"
        te << "7"
      end
      te << "5" if blink?
      te << "2" if faint?
      if fg = @foreground
        te << fg.fg_sgr
        te_ws << fg.fg_sgr if reverse
        te_space << fg.fg_sgr if use_space_styler
      end
      if bg = @background
        te << bg.bg_sgr
        te_ws << bg.bg_sgr if color_ws
        te_space << bg.bg_sgr if use_space_styler
      end
      if ul = @underline_color
        te << ul.ul_sgr
        te_ws << ul.ul_sgr if color_ws
        te_space << ul.ul_sgr if use_space_styler
      end
      te << "4" if underline
      te << "9" if strikethrough
      te_space << "4" if underline_spaces
      te_space << "9" if strike_spaces

      text_style = Ansi::SGR.new(te)
      space_style = Ansi::SGR.new(te_space)
      ws_style = Ansi::SGR.new(te_ws)

      str = convert_tabs(str).gsub("\r\n", "\n")
      inline = inline?
      str = str.delete('\n') if inline

      width = self.width - horizontal_border_size
      height = self.height - vertical_border_size

      if !inline && width > 0
        str = Style.wrap(str, width - padding_left - padding_right)
      end

      str = String.build(str.bytesize + 16) do |io|
        str.split('\n').each_with_index do |line, i|
          io << '\n' if i > 0
          if use_space_styler
            line.each_char do |c|
              (c.whitespace? ? space_style : text_style).styled(io, c.to_s)
            end
          else
            text_style.styled(io, line)
          end
        end
      end

      unless inline
        str = Style.pad(str, -padding_left, ws_style) if padding_left > 0
        str = Style.pad(str, padding_right, ws_style) if padding_right > 0
        str = "\n" * padding_top + str if padding_top > 0
        str += "\n" * padding_bottom if padding_bottom > 0
      end

      str = Style.align_vertical(str, align_vertical, height) if height > 0

      if str.count('\n') != 0 || width != 0
        str = Style.align_horizontal(str, align_horizontal, width, ws_style)
      end

      unless inline
        str = apply_border(str)
        str = apply_margins(str)
      end

      if max_width > 0
        str = str.split('\n').join('\n') { |l| Ansi.truncate(l, max_width) }
      end

      if max_height > 0
        lines = str.split('\n')
        str = lines.first(Math.min(max_height, lines.size)).join('\n')
      end

      str
    end

    private def convert_tabs(str : String) : String
      case tw = tab_width
      when -1 then str
      when  0 then str.delete('\t')
      else         str.gsub('\t', " " * tw)
      end
    end

    private def apply_border(str : String) : String
      border = border_style
      has_top = border_side?(@border_top)
      has_right = border_side?(@border_right)
      has_bottom = border_side?(@border_bottom)
      has_left = border_side?(@border_left)
      return str if border.none? || !(has_top || has_right || has_bottom || has_left)

      lines, width = Style.lines(str)
      left = border.left.presence || " "
      right = border.right.presence || " "
      width += Border.max_rune_width(left) if has_left
      width += Border.max_rune_width(right) if has_right

      String.build do |io|
        if has_top
          border_styled(io, Style.horizontal_edge(corner(border.top_left, has_left), border.top, corner(border.top_right, has_right), width), @border_top_foreground, @border_top_background)
          io << '\n'
        end
        left_chars = left.chars
        right_chars = right.chars
        lines.each_with_index do |line, i|
          if has_left
            border_styled(io, left_chars[i % left_chars.size].to_s, @border_left_foreground, @border_left_background)
          end
          io << line
          if has_right
            border_styled(io, right_chars[i % right_chars.size].to_s, @border_right_foreground, @border_right_background)
          end
          io << '\n' if i < lines.size - 1
        end
        if has_bottom
          io << '\n'
          border_styled(io, Style.horizontal_edge(corner(border.bottom_left, has_left), border.bottom, corner(border.bottom_right, has_right), width), @border_bottom_foreground, @border_bottom_background)
        end
      end
    end

    # Returns the first character of *corner*, a space when it has none, or nothing without the *side* it joins.
    private def corner(corner : String, side : Bool) : String
      side ? (corner[0]? || ' ').to_s : ""
    end

    private def border_styled(io : IO, text : String, fg : Color?, bg : Color?) : Nil
      params = [] of String
      fg.try { |c| params << c.fg_sgr }
      bg.try { |c| params << c.bg_sgr }
      Ansi::SGR.new(params).styled(io, text)
    end

    private def apply_margins(str : String) : String
      style = Ansi::SGR.new(@margin_background.try { |c| [c.bg_sgr] } || [] of String)
      str = Style.pad(str, -margin_left, style)
      str = Style.pad(str, margin_right, style)
      return str unless margin_top > 0 || margin_bottom > 0
      spaces = " " * Style.lines(str)[1]
      str = style.styled((spaces + "\n") * margin_top) + str if margin_top > 0
      str += style.styled(("\n" + spaces) * margin_bottom) if margin_bottom > 0
      str
    end

    # Returns how many rows *text* takes once rendered, none when it is empty.
    def rows(text : String) : Int32
      text.empty? ? 0 : Style.lines(render(text))[0].size
    end

    # Returns the lines of *s* (tabs expanded to 4 spaces) and the widest one's width.
    def self.lines(s : String) : {Array(String), Int32}
      lines = s.gsub('\t', "    ").gsub("\r\n", "\n").split('\n')
      {lines, lines.max_of { |l| Ansi.width(l) }}
    end

    # Wraps *s* to *width* cells, closing and reopening styles around each line break.
    def self.wrap(s : String, width : Int32) : String
      wrapped = Ansi.wrap(s, width)
      return wrapped unless wrapped.includes?('\e')
      Restyler.run(wrapped)
    end

    protected def self.pad(str : String, n : Int32, style : Ansi::SGR) : String
      return str if n == 0
      sp = style.styled(" " * n.abs)
      String.build(str.bytesize + sp.bytesize * 4) do |io|
        str.split('\n').each_with_index do |line, i|
          io << '\n' if i > 0
          if n > 0
            io << line << sp
          else
            io << sp << line
          end
        end
      end
    end

    protected def self.horizontal_edge(left : String, middle : String, right : String, width : Int32) : String
      middle = " " if middle.empty?
      lw = Ansi.width(left)
      rw = Ansi.width(right)
      chars = middle.chars
      String.build do |io|
        io << left
        i = 0
        j = 0
        while i < width - lw - rw
          c = chars[j]
          io << c
          i += Ansi.width(c.to_s)
          j = (j + 1) % chars.size
        end
        io << right
      end
    end

    protected def self.align_horizontal(str : String, pos : Position, width : Int32, style : Ansi::SGR) : String
      lines, widest = lines(str)
      String.build(str.bytesize + 16) do |io|
        lines.each_with_index do |l, i|
          lw = Ansi.width(l)
          short = widest - lw
          short += Math.max(0, width - (short + lw))
          if short > 0
            case pos
            when Pos::RIGHT
              l = style.styled(" " * short) + l
            when Pos::CENTER
              left = short // 2
              l = style.styled(" " * left) + l + style.styled(" " * (short - left))
            else
              l += style.styled(" " * short)
            end
          end
          io << l
          io << '\n' if i < lines.size - 1
        end
      end
    end

    protected def self.align_vertical(str : String, pos : Position, height : Int32) : String
      h = str.count('\n') + 1
      return str if height < h
      case pos
      when Pos::TOP
        str + "\n" * (height - h)
      when Pos::CENTER
        top = (height - h) // 2
        "\n" * top + str + "\n" * (height - h - top)
      when Pos::BOTTOM
        "\n" * (height - h) + str
      else
        str
      end
    end
  end

  # Closes the open SGR state before each line break of wrapped text and reopens it after.
  private module Restyler
    def self.run(s : String) : String
      active = [] of String
      String.build(s.bytesize + 32) do |io|
        bytes = s.to_slice
        Ansi.each_token(s) do |kind, offset, size, _|
          chunk = bytes[offset, size]
          if kind.control? && chunk[0] == '\n'.ord
            unless active.empty?
              io << Ansi::RESET
              io.write(chunk)
              io << "\e[" << active.join(';') << 'm'
              next
            end
          elsif kind.escape? && (params = Ansi.sgr_params?(String.new(chunk)))
            update(active, params)
          end
          io.write(chunk)
        end
        io << Ansi::RESET unless active.empty?
      end
    end

    private def self.update(active : Array(String), params : String) : Nil
      parts = params.split(';')
      i = 0
      while i < parts.size
        p = parts[i]
        if p.empty? || p == "0"
          active.clear
        elsif (p == "38" || p == "48" || p == "58") && i + 1 < parts.size
          n = parts[i + 1] == "5" ? 3 : 5
          active.concat(parts[i, n])
          i += n - 1
        else
          active << p
        end
        i += 1
      end
    end
  end

  # Returns the blocks *strs* placed side by side, aligned vertically at *pos*.
  def self.join_horizontal(pos : Position, strs : Array(String)) : String
    return "" if strs.empty?
    return strs[0] if strs.size == 1
    blocks = [] of Array(String)
    widths = [] of Int32
    max_height = 0
    strs.each do |s|
      lines, w = Style.lines(s)
      blocks << lines
      widths << w
      max_height = lines.size if lines.size > max_height
    end
    blocks.map! do |block|
      next block if block.size >= max_height
      extra = Array.new(max_height - block.size, "")
      before = (extra.size * Pos.clamp(pos)).round(mode: :ties_away).to_i
      extra.first(before) + block + extra.skip(before)
    end
    String.build do |io|
      max_height.times do |i|
        blocks.each_with_index do |block, j|
          io << block[i] << " " * (widths[j] - Ansi.width(block[i]))
        end
        io << '\n' if i < max_height - 1
      end
    end
  end

  # :ditto:
  def self.join_horizontal(pos : Position, *strs : String) : String
    join_horizontal(pos, strs.to_a)
  end

  # Returns *base* with *box* drawn over its middle, in a screen *width* by *height* cells; rows of *box*
  # past *height* are cut.
  def self.overlay(base : String, box : String, width : Int32, height : Int32) : String
    lines = base.split('\n')
    pane = box.split('\n')
    pane = pane.first(height) if height > 0
    box_width = pane.max_of? { |l| Ansi.width(l) } || 0
    x = Math.max(0, (width - box_width) // 2)
    y = Math.max(0, (Math.max(height, lines.size) - pane.size) // 2)
    draw_over(lines, pane, box_width, x, y)
  end

  # Returns *base* with *box* drawn over it from column *x* and row *y*, which count from 0.
  #
  # What lies left of or above *base* is cut. Elsewhere *base* grows to hold the box.
  def self.overlay(base : String, box : String, *, x : Int32, y : Int32) : String
    pane = box.split('\n')
    draw_over(base.split('\n'), pane, pane.max_of { |l| Ansi.width(l) }, x, y)
  end

  private def self.draw_over(lines : Array(String), pane : Array(String), box_width : Int32, x : Int32,
                             y : Int32) : String
    from = Math.max(0, x)
    to = x + box_width
    return lines.join('\n') if to <= from
    pane.each_with_index(y) do |row, n|
      next if n < 0
      while lines.size <= n
        lines << ""
      end
      line = lines[n]
      left = Ansi.truncate(line, from)
      left += " " * (from - Ansi.width(left))
      row = after(row, from - x)
      lines[n] = "#{left}\e[m#{row}#{" " * (to - from - Ansi.width(row))}\e[m#{after(line, to)}"
    end
    lines.join('\n')
  end

  # Returns *line* without its first *n* cells. A wide character cut in half becomes a blank, so that what follows
  # stays in its column.
  private def self.after(line : String, n : Int32) : String
    width = Ansi.width(line) - n
    return "" if width <= 0
    rest = Ansi.truncate_left(line, n)
    return rest if Ansi.width(rest) == width
    rest = Ansi.truncate_left(line, n + 1, " ")
    Ansi.width(rest) == 0 ? "#{rest} " : rest
  end

  # Returns *columns* of rows side by side, *gap* columns apart.
  def self.side_by_side(columns : Array(Array(String)), gap : Int32 = 3) : String
    widths = columns.map { |rows| rows.max_of? { |r| Ansi.width(r) } || 0 }
    height = columns.max_of?(&.size) || 0
    String.build do |io|
      height.times do |i|
        io << '\n' if i > 0
        row = String.build do |line|
          columns.each_with_index do |rows, c|
            cell = rows[i]? || ""
            line << " " * gap if c > 0
            line << cell << " " * (widths[c] - Ansi.width(cell))
          end
        end
        io << row.rstrip
      end
    end
  end

  # Returns the blocks *strs* stacked, aligned horizontally at *pos*.
  def self.join_vertical(pos : Position, strs : Array(String)) : String
    return "" if strs.empty?
    return strs[0] if strs.size == 1
    blocks = strs.map { |s| Style.lines(s) }
    max_width = blocks.max_of { |(_, w)| w }
    String.build do |io|
      blocks.each_with_index do |(lines, _), i|
        lines.each_with_index do |line, j|
          w = max_width - Ansi.width(line)
          before = (w * Pos.clamp(pos)).round(mode: :ties_away).to_i
          io << " " * before << line << " " * (w - before)
          io << '\n' unless i == blocks.size - 1 && j == lines.size - 1
        end
      end
    end
  end

  # :ditto:
  def self.join_vertical(pos : Position, *strs : String) : String
    join_vertical(pos, strs.to_a)
  end

  # Returns *str* placed in a *width* x *height* box at the given positions.
  def self.place(width : Int32, height : Int32, h : Position, v : Position, str : String) : String
    place_vertical(height, v, place_horizontal(width, h, str))
  end

  # Returns *str* padded to *width* cells, placed at *pos*.
  def self.place_horizontal(width : Int32, pos : Position, str : String) : String
    lines, content = Style.lines(str)
    gap = width - content
    return str if gap <= 0
    String.build do |io|
      lines.each_with_index do |l, i|
        short = Math.max(0, content - Ansi.width(l))
        total = gap + short
        case pos
        when Pos::LEFT  then io << l << " " * total
        when Pos::RIGHT then io << " " * total << l
        else
          split = (total * Pos.clamp(pos)).round(mode: :ties_away).to_i
          left = total - split
          right = total - left
          io << " " * left << l << " " * right
        end
        io << '\n' if i < lines.size - 1
      end
    end
  end

  # Returns *str* padded to *height* lines, placed at *pos*.
  def self.place_vertical(height : Int32, pos : Position, str : String) : String
    gap = height - (str.count('\n') + 1)
    return str if gap <= 0
    _, width = Style.lines(str)
    empty = " " * width
    case pos
    when Pos::TOP
      str + ("\n" + empty) * gap
    when Pos::BOTTOM
      (empty + "\n") * gap + str
    else
      split = (gap * Pos.clamp(pos)).round(mode: :ties_away).to_i
      top = gap - split
      bottom = gap - top
      (empty + "\n") * top + str + ("\n" + empty) * bottom
    end
  end
end

module TUIUtil
  # The characters that draw a box around a block of text.
  record Border,
    top : String = "", bottom : String = "", left : String = "", right : String = "",
    top_left : String = "", top_right : String = "", bottom_left : String = "", bottom_right : String = "",
    middle_left : String = "", middle_right : String = "", middle : String = "",
    middle_top : String = "", middle_bottom : String = "" do
    NONE = Border.new

    NORMAL           = Border.new("─", "─", "│", "│", "┌", "┐", "└", "┘", "├", "┤", "┼", "┬", "┴")
    ROUNDED          = Border.new("─", "─", "│", "│", "╭", "╮", "╰", "╯", "├", "┤", "┼", "┬", "┴")
    BLOCK            = Border.new("█", "█", "█", "█", "█", "█", "█", "█", "█", "█", "█", "█", "█")
    OUTER_HALF_BLOCK = Border.new("▀", "▄", "▌", "▐", "▛", "▜", "▙", "▟")
    INNER_HALF_BLOCK = Border.new("▄", "▀", "▐", "▌", "▗", "▖", "▝", "▘")
    THICK            = Border.new("━", "━", "┃", "┃", "┏", "┓", "┗", "┛", "┣", "┫", "╋", "┳", "┻")
    DOUBLE           = Border.new("═", "═", "║", "║", "╔", "╗", "╚", "╝", "╠", "╣", "╬", "╦", "╩")
    HIDDEN           = Border.new(" ", " ", " ", " ", " ", " ", " ", " ", " ", " ", " ", " ", " ")
    MARKDOWN         = Border.new("-", "-", "|", "|", "|", "|", "|", "|", "|", "|", "|", "|", "|")
    ASCII            = Border.new("-", "-", "|", "|", "+", "+", "+", "+", "+", "+", "+", "+", "+")

    # The borders by name.
    NAMED = {
      "double"  => DOUBLE,
      "hidden"  => HIDDEN,
      "none"    => NONE,
      "normal"  => NORMAL,
      "rounded" => ROUNDED,
      "thick"   => THICK,
    }

    def none? : Bool
      self == NONE
    end

    def top_size : Int32
      edge_width(top_left, top, top_right)
    end

    def right_size : Int32
      edge_width(top_right, right, bottom_right)
    end

    def bottom_size : Int32
      edge_width(bottom_left, bottom, bottom_right)
    end

    def left_size : Int32
      edge_width(top_left, left, bottom_left)
    end

    private def edge_width(*parts : String) : Int32
      parts.max_of { |part| Border.max_rune_width(part) }
    end

    # Returns the widest grapheme of *s*.
    def self.max_rune_width(s : String) : Int32
      w = 0
      Ansi.each_token(s) { |kind, _, _, cw| w = cw if kind.text? && cw > w }
      w
    end
  end
end

module TUIUtil::Ansi
  # An SGR attribute list, rendered as `ESC [ p1 ; p2 ... m`.
  struct SGR
    getter params : Array(String)

    def initialize(@params = [] of String)
    end

    def empty? : Bool
      @params.empty?
    end

    # Returns a copy with *param* appended.
    def +(param : String) : SGR
      SGR.new(@params + [param])
    end

    # Returns the escape sequence; an empty list renders as a reset.
    def to_s(io : IO) : Nil
      if @params.empty?
        io << RESET
      else
        io << "\e["
        @params.join(io, ';')
        io << 'm'
      end
    end

    # Returns *text* wrapped in this style and a reset, or *text* when the list is empty.
    def styled(text : String) : String
      return text if @params.empty?
      "#{self}#{text}#{RESET}"
    end

    # Writes *text* wrapped in this style and a reset.
    def styled(io : IO, text : String) : Nil
      if @params.empty?
        io << text
      else
        io << self << text << RESET
      end
    end
  end

  # Returns the parameters of the CSI sequence *seq* when it is an SGR (`ESC [ ... m`).
  def self.sgr_params?(seq : String) : String?
    return nil unless seq.size >= 3 && seq.starts_with?("\e[") && seq.ends_with?('m')
    body = seq[2...-1]
    return nil if body.each_char.any? { |c| !(c.ascii_number? || c == ';' || c == ':') }
    body
  end
end

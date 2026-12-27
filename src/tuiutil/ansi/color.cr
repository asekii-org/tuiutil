module TUIUtil
  # A terminal color: one of the 16 basic colors, an xterm 256-color index, or 24-bit RGB.
  struct Color
    enum Kind : UInt8
      Basic
      Indexed
      RGB
    end

    getter kind : Kind
    getter value : UInt32

    def initialize(@kind : Kind, @value : UInt32)
    end

    # Returns a basic color (0-15).
    def self.basic(n : Int) : Color
      new(Kind::Basic, n.to_u32)
    end

    # Returns an xterm 256-color index.
    def self.indexed(n : Int) : Color
      new(Kind::Indexed, n.to_u32)
    end

    # Returns a 24-bit color.
    def self.rgb(r : Int, g : Int, b : Int) : Color
      new(Kind::RGB, (r.to_u32 << 16) | (g.to_u32 << 8) | b.to_u32)
    end

    # Parses *s* as lipgloss does: `#rgb`, `#rrggbb`, a number below 16 (basic),
    # below 256 (indexed) or above (packed RGB). Returns `nil` for anything else.
    def self.parse?(s : String) : Color?
      if s.starts_with?('#')
        return parse_hex?(s)
      end
      i = s.to_i64?(whitespace: false, underscore: false, prefix: false, strict: true)
      return nil unless i
      i = -i if i < 0
      if i < 16
        basic(i)
      elsif i < 256
        indexed(i)
      else
        rgb((i >> 16) & 0xff, (i >> 8) & 0xff, i & 0xff)
      end
    end

    private def self.parse_hex?(s : String) : Color?
      digits = s.to_slice
      case digits.size
      when 7
        r = hex2(digits[1], digits[2]) || return nil
        g = hex2(digits[3], digits[4]) || return nil
        b = hex2(digits[5], digits[6]) || return nil
        rgb(r, g, b)
      when 4
        r = hex1(digits[1]) || return nil
        g = hex1(digits[2]) || return nil
        b = hex1(digits[3]) || return nil
        rgb(r * 17, g * 17, b * 17)
      end
    end

    private def self.hex1(b : UInt8) : Int32?
      case b
      when '0'.ord..'9'.ord then b.to_i - '0'.ord
      when 'a'.ord..'f'.ord then b.to_i - 'a'.ord + 10
      when 'A'.ord..'F'.ord then b.to_i - 'A'.ord + 10
      end
    end

    private def self.hex2(a : UInt8, b : UInt8) : Int32?
      hi = hex1(a) || return nil
      lo = hex1(b) || return nil
      hi * 16 + lo
    end

    # Returns the color a terminal reports as `rgb:r/g/b`, `rgba:r/g/b/a` or `#rgb`, with one to four hex digits for
    # each part, or nil for anything else.
    # :nodoc:
    def self.parse_x11?(s : String) : Color?
      parts = if digits = s.lchop?('#')
                return nil unless digits.size.in?(3, 6, 9, 12)
                digits.scan(/.{#{digits.size // 3}}/).map(&.[0])
              elsif s.starts_with?("rgb:") || s.starts_with?("rgba:")
                s.partition(':')[2].split('/')
              end
      return nil unless parts && parts.size >= 3
      r, g, b = parts.first(3).map do |part|
        return nil unless 1 <= part.size <= 4 && part.each_char.all?(&.hex?)
        (part.to_i(16) * 255 / (16 ** part.size - 1)).round.to_i
      end
      rgb(r, g, b)
    end

    # Returns the brightness, from 0 to 255.
    # :nodoc:
    def luma : Float64
      r, g, b = rgb
      0.299 * r + 0.587 * g + 0.114 * b
    end

    # Returns the red, green and blue components.
    def rgb : {Int32, Int32, Int32}
      case @kind
      in .rgb?
        {((@value >> 16) & 0xff).to_i, ((@value >> 8) & 0xff).to_i, (@value & 0xff).to_i}
      in .basic?, .indexed?
        Palette.rgb(@value.to_i)
      end
    end

    # Returns this color mixed with *other*; *amount* is the share of *other*, from 0 to 1.
    #
    # The result is always 24-bit. Basic and indexed colors count with their xterm
    # default values, not with the colors the terminal is set to.
    def blend(other : Color, amount : Float64) : Color
      amount = amount.clamp(0.0, 1.0)
      r1, g1, b1 = rgb
      r2, g2, b2 = other.rgb
      Color.rgb(mix(r1, r2, amount), mix(g1, g2, amount), mix(b1, b2, amount))
    end

    private def mix(from : Int32, to : Int32, amount : Float64) : Int32
      (from + (to - from) * amount).round.to_i
    end

    # Returns the SGR parameters that select this color as foreground.
    def fg_sgr : String
      sgr(30, 90, 38)
    end

    # Returns the SGR parameters that select this color as background.
    def bg_sgr : String
      sgr(40, 100, 48)
    end

    # Returns the SGR parameters that select this color as underline color.
    def ul_sgr : String
      # Joined with colons, so a terminal that does not know 58 skips the color as a whole.
      case @kind
      in .basic?, .indexed? then "58:5:#{@value}"
      in .rgb?
        r, g, b = rgb
        "58:2::#{r}:#{g}:#{b}"
      end
    end

    private def sgr(base : Int32, bright : Int32, ext : Int32) : String
      case @kind
      in .basic?
        @value < 8 ? (base + @value).to_s : (bright + @value - 8).to_s
      in .indexed?
        "#{ext};5;#{@value}"
      in .rgb?
        r, g, b = rgb
        "#{ext};2;#{r};#{g};#{b}"
      end
    end

    # Returns the nearest xterm 256-palette color, as x/ansi `Convert256` does.
    def to_256 : Color
      return self unless @kind.rgb?
      r8, g8, b8 = rgb
      # colorful.MakeColor round-trips through 16-bit premultiplied channels.
      r = (r8 * 257).to_f / 65535.0 * 255
      g = (g8 * 257).to_f / 65535.0 * 255
      b = (b8 * 257).to_f / 65535.0 * 255
      qr = Palette.to_6cube(r)
      qg = Palette.to_6cube(g)
      qb = Palette.to_6cube(b)
      cr = Palette::Q2C[qr]
      cg = Palette::Q2C[qg]
      cb = Palette::Q2C[qb]
      ci = 36 * qr + 6 * qg + qb
      return Color.indexed(16 + ci) if cr == r.to_i && cg == g.to_i && cb == b.to_i

      grey_avg = (r + g + b).to_i // 3
      grey_idx = grey_avg > 238 ? 23 : (grey_avg - 3) // 10
      grey = 8 + 10 * grey_idx

      src = {r8 * 257 / 65535.0, g8 * 257 / 65535.0, b8 * 257 / 65535.0}
      color_dist = HSLuv.distance(src, {cr / 255.0, cg / 255.0, cb / 255.0})
      gray_dist = HSLuv.distance(src, {grey / 255.0, grey / 255.0, grey / 255.0})
      color_dist <= gray_dist ? Color.indexed(16 + ci) : Color.indexed(232 + grey_idx)
    end

    # Returns the nearest of the 16 basic colors.
    def to_16 : Color
      case @kind
      in .basic?   then self
      in .indexed? then Color.basic(Palette::TO_16[@value])
      in .rgb?     then Color.basic(Palette::TO_16[to_256.value])
      end
    end

    # The xterm palette and its reductions.
    module Palette
      Q2C = StaticArray[0x00, 0x5f, 0x87, 0xaf, 0xd7, 0xff]

      BASIC = StaticArray[
        {0x00, 0x00, 0x00}, {0x80, 0x00, 0x00}, {0x00, 0x80, 0x00}, {0x80, 0x80, 0x00},
        {0x00, 0x00, 0x80}, {0x80, 0x00, 0x80}, {0x00, 0x80, 0x80}, {0xc0, 0xc0, 0xc0},
        {0x80, 0x80, 0x80}, {0xff, 0x00, 0x00}, {0x00, 0xff, 0x00}, {0xff, 0xff, 0x00},
        {0x00, 0x00, 0xff}, {0xff, 0x00, 0xff}, {0x00, 0xff, 0xff}, {0xff, 0xff, 0xff},
      ]

      TO_16 = StaticArray[
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0, 4, 4, 4, 12, 12, 2, 6, 4, 4, 12, 12, 2, 2, 6, 4,
        12, 12, 2, 2, 2, 6, 12, 12, 10, 10, 10, 10, 14, 12, 10, 10, 10, 10, 10, 14, 1, 5, 4, 4, 12, 12, 3, 8, 4, 4,
        12, 12, 2, 2, 6, 4, 12, 12, 2, 2, 2, 6, 12, 12, 10, 10, 10, 10, 14, 12, 10, 10, 10, 10, 10, 14, 1, 1, 5, 4,
        12, 12, 1, 1, 5, 4, 12, 12, 3, 3, 8, 4, 12, 12, 2, 2, 2, 6, 12, 12, 10, 10, 10, 10, 14, 12, 10, 10, 10, 10,
        10, 14, 1, 1, 1, 5, 12, 12, 1, 1, 1, 5, 12, 12, 1, 1, 1, 5, 12, 12, 3, 3, 3, 7, 12, 12, 10, 10, 10, 10, 14, 12,
        10, 10, 10, 10, 10, 14, 9, 9, 9, 9, 13, 12, 9, 9, 9, 9, 13, 12, 9, 9, 9, 9, 13, 12, 9, 9, 9, 9, 13, 12, 11, 11,
        11, 11, 7, 12, 10, 10, 10, 10, 10, 14, 9, 9, 9, 9, 9, 13, 9, 9, 9, 9, 9, 13, 9, 9, 9, 9, 9, 13, 9, 9, 9, 9, 9,
        13, 9, 9, 9, 9, 9, 13, 11, 11, 11, 11, 11, 15, 0, 0, 0, 0, 0, 0, 8, 8, 8, 8, 8, 8, 7, 7, 7, 7, 7, 7, 15, 15,
        15, 15, 15, 15,
      ]

      def self.rgb(i : Int32) : {Int32, Int32, Int32}
        if i < 16
          BASIC[i]
        elsif i < 232
          c = i - 16
          {Q2C[c // 36], Q2C[(c // 6) % 6], Q2C[c % 6]}
        else
          g = 8 + 10 * (i - 232)
          {g, g, g}
        end
      end

      def self.to_6cube(v : Float64) : Int32
        return 0 if v < 48
        return 1 if v < 115
        ((v - 35) / 40).to_i
      end
    end

    # HSLuv distance, as go-colorful computes it.
    module HSLuv
      WHITE = {0.95045592705167, 1.0, 1.089057750759878}
      M     = StaticArray[
        {3.2409699419045214, -1.5373831775700935, -0.49861076029300328},
        {-0.96924363628087983, 1.8759675015077207, 0.041555057407175613},
        {0.055630079696993609, -0.20397695888897657, 1.0569715142428786},
      ]
      KAPPA   =     903.2962962962963
      EPSILON = 0.0088564516790356308

      def self.distance(a : {Float64, Float64, Float64}, b : {Float64, Float64, Float64}) : Float64
        h1, s1, l1 = hsluv(a)
        h2, s2, l2 = hsluv(b)
        Math.sqrt(((h1 - h2) / 100.0) ** 2 + (s1 - s2) ** 2 + (l1 - l2) ** 2)
      end

      def self.hsluv(c : {Float64, Float64, Float64}) : {Float64, Float64, Float64}
        r, g, b = c.map { |v| linearize(v) }
        x = 0.41239079926595948 * r + 0.35758433938387796 * g + 0.18048078840183429 * b
        y = 0.21263900587151036 * r + 0.71516867876775593 * g + 0.072192315360733715 * b
        z = 0.019330818715591851 * r + 0.11919477979462599 * g + 0.95053215224966058 * b
        l, u, v = xyz_to_luv(x, y, z)
        h = if (v - u).abs > 1e-4 && u.abs > 1e-4
              (57.29577951308232087721 * Math.atan2(v, u) + 360.0) % 360.0
            else
              0.0
            end
        chroma = Math.sqrt(u * u + v * v)
        lch_to_hsluv(l, chroma, h)
      end

      private def self.linearize(v : Float64) : Float64
        v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4
      end

      private def self.xyz_to_luv(x : Float64, y : Float64, z : Float64) : {Float64, Float64, Float64}
        wy = WHITE[1]
        l = if y / wy <= 6.0 / 29.0 * 6.0 / 29.0 * 6.0 / 29.0
              y / wy * (29.0 / 3.0 * 29.0 / 3.0 * 29.0 / 3.0) / 100.0
            else
              1.16 * Math.cbrt(y / wy) - 0.16
            end
        ubis, vbis = uv(x, y, z)
        un, vn = uv(*WHITE)
        {l, 13.0 * l * (ubis - un), 13.0 * l * (vbis - vn)}
      end

      private def self.uv(x : Float64, y : Float64, z : Float64) : {Float64, Float64}
        denom = x + 15.0 * y + 3.0 * z
        denom == 0.0 ? {0.0, 0.0} : {4.0 * x / denom, 9.0 * y / denom}
      end

      private def self.lch_to_hsluv(l : Float64, c : Float64, h : Float64) : {Float64, Float64, Float64}
        c *= 100.0
        l *= 100.0
        s = if l > 99.9999999 || l < 0.00000001
              0.0
            else
              c / max_chroma(l, h) * 100.0
            end
        {h, (s / 100.0).clamp(0.0, 1.0), (l / 100.0).clamp(0.0, 1.0)}
      end

      private def self.max_chroma(l : Float64, h : Float64) : Float64
        rad = h / 360.0 * Math::PI * 2.0
        min = Float64::MAX
        sub1 = (l + 16.0) ** 3 / 1560896.0
        sub2 = sub1 > EPSILON ? sub1 : l / KAPPA
        3.times do |i|
          m = M[i]
          2.times do |k|
            top1 = (284517.0 * m[0] - 94839.0 * m[2]) * sub2
            top2 = (838422.0 * m[2] + 769860.0 * m[1] + 731718.0 * m[0]) * l * sub2 - 769860.0 * k * l
            bottom = (632260.0 * m[2] - 126452.0 * m[1]) * sub2 + 126452.0 * k
            length = (top2 / bottom) / (Math.sin(rad) - (top1 / bottom) * Math.cos(rad))
            min = length if length > 0.0 && length < min
          end
        end
        min
      end
    end
  end
end

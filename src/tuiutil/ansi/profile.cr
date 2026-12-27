module TUIUtil::Ansi
  # The colors a terminal can show, from none to 24-bit; ordered so a higher value shows more.
  enum Profile : UInt8
    Unknown
    NoTTY
    ASCII
    ANSI
    ANSI256
    TrueColor

    # Returns the profile for *io* under *env*, as colorprofile's `Detect` does.
    def self.detect(io : IO, env : Hash(String, String) = ENV.to_h) : Profile
      isatty = Env.bool?(env, "TTY_FORCE") || (io.is_a?(IO::FileDescriptor) && io.tty?)
      term = env["TERM"]?
      dumb = term.nil? || term == "dumb"
      envp = from_env(isatty, env)
      return envp if envp.true_color? || Env.bool?(env, "NO_COLOR")
      if isatty && !dumb && term
        return {envp, Terminfo.profile(term), tmux(env)}.max
      end
      envp
    end

    private def self.from_env(isatty : Bool, env : Hash(String, String)) : Profile
      term = env["TERM"]?
      dumb = term.nil? || term == "dumb"
      envp = env_profile(env)
      p = !isatty || dumb ? NoTTY : envp
      if Env.bool?(env, "NO_COLOR") && isatty
        p = ASCII if p > ASCII
        return p
      end
      if Env.bool?(env, "CLICOLOR_FORCE")
        p = ANSI if p < ANSI
        p = envp if envp > p
        return p
      end
      if Env.bool?(env, "CLICOLOR") && isatty && !dumb && p < ANSI
        p = ANSI
      end
      p
    end

    private def self.env_profile(env : Hash(String, String)) : Profile
      term = env["TERM"]? || ""
      p = term.empty? || term == "dumb" ? NoTTY : ANSI
      if {"alacritty", "contour", "foot", "ghostty", "kitty", "rio", "st", "wezterm"}.any? { |t| term.includes?(t) }
        return TrueColor
      end
      if term.starts_with?("tmux") || term.starts_with?("screen")
        p = ANSI256 if p < ANSI256
      end
      return TrueColor unless env["WT_SESSION"]?.presence.nil?
      return TrueColor if Env.bool?(env, "GOOGLE_CLOUD_SHELL")
      colorterm = (env["COLORTERM"]? || "").downcase
      if colorterm.in?("truecolor", "24bit", "yes", "true") && !term.starts_with?("screen") && !term.starts_with?("tmux")
        return TrueColor
      end
      p = ANSI256 if term.ends_with?("256color") && p < ANSI256
      return TrueColor if term.ends_with?("direct")
      p
    end

    private def self.tmux(env : Hash(String, String)) : Profile
      return NoTTY if env["TMUX"]?.presence.nil?
      output = IO::Memory.new
      status = Process.run("tmux", ["info"], output: output, error: Process::Redirect::Close) rescue return ANSI256
      return ANSI256 unless status.success?
      output.to_s.each_line do |line|
        return TrueColor if (line.includes?("Tc") || line.includes?("RGB")) && line.includes?("true")
      end
      ANSI256
    end

    # Returns *text* with its colors reduced to this profile; `NoTTY` and lower strip every escape sequence.
    def convert(text : String) : String
      case self
      when .true_color?        then text
      when .no_tty?, .unknown? then Ansi.strip(text)
      else
        return text unless text.includes?('\e')
        String.build(text.bytesize) do |io|
          bytes = text.to_slice
          Ansi.each_token(text) do |kind, offset, size, _|
            if kind.escape? && (params = Ansi.sgr_params?(text.byte_slice(offset, size)))
              downsample(io, params)
            else
              io.write(bytes[offset, size])
            end
          end
        end
      end
    end

    # Returns *color* as this profile shows it, or `nil` when it shows no color.
    def convert(color : Color) : Color?
      return nil if self <= ASCII
      return color if true_color?
      case color.kind
      in .basic?   then color
      in .indexed? then ansi? ? color.to_16 : color
      in .rgb?     then ansi256? ? color.to_256 : color.to_16
      end
    end

    private def downsample(io : IO, params : String) : Nil
      ps = Ansi::SgrParams.new(params)
      parts = [] of String
      i = 0
      while i < ps.size
        p = ps.value(i)
        if ps.more?(i) && !p.in?(38, 48, 58)
          # Sub-parameters belong to their parameter: `4:3` is a curly underline, `4;3` underlined italics.
          parts << String.build do |group|
            group << p
            while ps.more?(i)
              i += 1
              group << ':' << ps.value(i)
            end
          end
          i += 1
          next
        end
        case p
        when 0
          parts << ""
        when 38, 48, 58
          c, used = ps.read_color(i)
          i += used - 1 if used > 0
          if self >= ANSI
            cc = c.try { |col| convert(col) }
            parts << case p
            when 38 then cc ? cc.fg_sgr : "39"
            when 48 then cc ? cc.bg_sgr : "49"
            else         cc ? cc.ul_sgr : "59"
            end
          end
        when 30..37, 39, 40..47, 49, 59, 90..97, 100..107
          parts << p.to_s if self >= ANSI
        else
          parts << p.to_s
        end
        i += 1
      end
      io << SGR.new(parts)
    end
  end

  # SGR parameters split on `;` and `:`, each remembering whether a `:` sub-parameter follows.
  struct SgrParams # :nodoc:
    @values = [] of Int32
    @more = [] of Bool

    def initialize(params : String)
      params.split(';').each do |group|
        subs = group.split(':')
        subs.each_with_index do |sub, j|
          @values << (sub.to_i? || -1)
          @more << (j < subs.size - 1)
        end
      end
    end

    def size : Int32
      @values.size
    end

    def value(i : Int32) : Int32
      v = @values[i]
      v < 0 ? 0 : v
    end

    def more?(i : Int32) : Bool
      @more[i]
    end

    # Reads a 38/48/58 color starting at *i*; returns the color and the parameters used.
    def read_color(i : Int32) : {Color?, Int32}
      return {nil, 0} if i + 1 >= size
      colon = more?(i)
      kind = value(i + 1)
      case kind
      when 5
        return {nil, 0} if i + 2 >= size
        {Color.indexed(value(i + 2) & 0xff), 3}
      when 2
        if colon && i + 5 < size && more?(i + 4)
          # 38:2:<colorspace>:r:g:b
          {Color.rgb(value(i + 3) & 0xff, value(i + 4) & 0xff, value(i + 5) & 0xff), 6}
        elsif i + 4 < size
          {Color.rgb(value(i + 2) & 0xff, value(i + 3) & 0xff, value(i + 4) & 0xff), 5}
        else
          {nil, 0}
        end
      else
        {nil, 2}
      end
    end
  end

  # Environment lookups as Go's `strconv.ParseBool` reads them.
  module Env
    def self.bool?(env : Hash(String, String), key : String) : Bool
      env[key]?.in?("1", "t", "T", "TRUE", "true", "True")
    end
  end

  # Reads the extended boolean capabilities of a compiled terminfo entry.
  module Terminfo
    def self.profile(term : String) : Profile
      caps = extended_bools(term)
      caps.includes?("Tc") || caps.includes?("RGB") ? Profile::TrueColor : Profile::ANSI
    end

    def self.extended_bools(term : String) : Array(String)
      path = find(term) || return [] of String
      parse(File.read(path).to_slice)
    rescue
      [] of String
    end

    private def self.find(term : String) : String?
      dirs = [] of String
      ENV["TERMINFO"]?.try { |d| dirs << d }
      ENV["HOME"]?.try { |h| dirs << File.join(h, ".terminfo") }
      ENV["TERMINFO_DIRS"]?.try { |ds| dirs.concat(ds.split(':').reject(&.empty?)) }
      dirs.concat(%w(/etc/terminfo /lib/terminfo /usr/share/terminfo /usr/lib/terminfo))
      dirs.each do |dir|
        [term[0].to_s, term[0].ord.to_s(16)].each do |sub|
          path = File.join(dir, sub, term)
          return path if File.file?(path)
        end
      end
      nil
    end

    private def self.parse(data : Bytes) : Array(String)
      short = ->(off : Int32) { IO::ByteFormat::LittleEndian.decode(Int16, data[off, 2]).to_i }
      magic = short.call(0)
      num_size = magic == 0o1036 ? 4 : 2
      names, bools, nums, strs, table = (1..5).map { |k| short.call(k * 2) }
      pos = 12 + names + bools
      pos += 1 if pos.odd?
      pos += nums * num_size + strs * 2 + table
      pos += 1 if pos.odd?
      return [] of String if pos + 10 > data.size
      ext_bools, ext_nums, ext_strs, _, ext_table = (0..4).map { |k| short.call(pos + k * 2) }
      pos += 10
      values = data[pos, ext_bools]
      pos += ext_bools
      pos += 1 if pos.odd?
      pos += ext_nums * num_size + (ext_strs + ext_bools + ext_nums + ext_strs) * 2
      entries = String.new(data[pos, ext_table]).split('\0')
      entries.pop if entries.last?.try(&.empty?)
      cap_names = entries.last(ext_bools + ext_nums + ext_strs)
      result = [] of String
      ext_bools.times { |k| result << cap_names[k] if values[k] == 1 }
      result
    end
  end
end

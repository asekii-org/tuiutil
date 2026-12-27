module TUIUtil
  module Clipboard
    # The desktop's clipboard programs. All calls wait for the program, so they belong in commands.
    # :nodoc:
    module Desktop
      # How to call one pair of clipboard programs. *type* is the option that names a MIME type and *list* the arguments
      # that list the types on offer; both are nil for programs that know only text. *primary* is nil for those without
      # a primary selection.
      private record Tool, paste : String, paste_args : Array(String), copy : String, copy_args : Array(String),
        clipboard : Array(String), primary : Array(String)?, type : String? = nil, list : Array(String)? = nil do
        def selection(primary : Bool) : Array(String)?
          primary ? @primary : @clipboard
        end
      end

      private NONE  = [] of String
      private TOOLS = [
        Tool.new("wl-paste", ["--no-newline"], "wl-copy", NONE, NONE, ["--primary"], "--type", ["--list-types"]),
        Tool.new("xclip", ["-out"], "xclip", ["-in"], ["-selection", "clipboard"], ["-selection", "primary"], "-target",
          ["-out", "-target", "TARGETS"]),
        Tool.new("xsel", ["--output"], "xsel", ["--input"], ["--clipboard"], ["--primary"]),
        Tool.new("pbpaste", NONE, "pbcopy", NONE, NONE, nil),
      ]

      # What X11 lists besides types.
      private PSEUDO_TYPES = {"TARGETS", "TIMESTAMP", "MULTIPLE", "SAVE_TARGETS", "DELETE"}
      # What the programs say when the clipboard is empty, which they report as a failure.
      private EMPTY = {"Nothing is copied", "No selection", "TARGETS not available"}

      # One at a time keeps a paste from reading before an earlier copy lands.
      @@lock = Mutex.new

      # Returns the clipboard's text, or nil when no program gives it.
      def self.text(primary : Bool = false) : String?
        @@lock.synchronize { each_tool(primary) { |tool, selection| read_text(tool, selection).try { |text| return text } } }
        nil
      end

      # Writes *text* and returns whether a program took it.
      def self.write(text : String, primary : Bool = false) : Bool
        @@lock.synchronize do
          each_tool(primary) do |tool, selection|
            return true if feed(tool.copy, tool.copy_args + selection, text.to_slice)
          end
        end
        false
      end

      # Returns the types on offer, or nil when no program can tell.
      def self.types(primary : Bool = false) : Array(String)?
        @@lock.synchronize { each_tool(primary) { |tool, selection| list(tool, selection).try { |types| return types } } }
        nil
      end

      # Returns the data of those of *mimes* the clipboard has, or nil when no program can tell.
      def self.read(mimes : Array(String), primary : Bool = false) : Hash(String, Bytes)?
        @@lock.synchronize do
          each_tool(primary) do |tool, selection|
            next unless types = list(tool, selection)
            data = {} of String => Bytes
            mimes.each do |mime|
              next unless name = Clipboard.offered(mime, types)
              bytes = if type = tool.type
                        capture(tool.paste, tool.paste_args + selection + [type, name])
                      else
                        read_text(tool, selection).try(&.to_slice)
                      end
              data[mime] = bytes if bytes
            end
            return data
          end
        end
        nil
      end

      # Writes the first type of *data*, or its text where a program knows only that, since each holds one type.
      # Returns the type written, or nil when no program took it.
      def self.write(data : Hash(String, Bytes), primary : Bool = false) : String?
        @@lock.synchronize do
          each_tool(primary) do |tool, selection|
            type = tool.type
            mime = type ? data.first_key : data.each_key.find { |name| Clipboard.text?(name) } || next
            # Left to themselves the programs offer text under all of its names.
            args = type && !Clipboard.text?(mime) ? [type, mime] : NONE
            return mime if feed(tool.copy, tool.copy_args + selection + args, data[mime])
          end
        end
        nil
      end

      private def self.each_tool(primary : Bool, & : Tool, Array(String) ->) : Nil
        TOOLS.each do |tool|
          next unless selection = tool.selection(primary)
          yield tool, selection if Process.find_executable(tool.paste)
        end
      end

      private def self.list(tool : Tool, selection : Array(String)) : Array(String)?
        unless args = tool.list
          text = read_text(tool, selection) || return
          return text.empty? ? NONE : [TEXT]
        end
        output, error = IO::Memory.new, IO::Memory.new
        status = Process.run(tool.paste, args + selection, input: Process::Redirect::Close, output: output, error: error)
        if status.success?
          output.to_s.scrub.split.uniq!.reject { |type| PSEUDO_TYPES.includes?(type) }
        elsif EMPTY.any? { |message| error.to_s.includes?(message) }
          NONE
        end
      end

      private def self.read_text(tool : Tool, selection : Array(String)) : String?
        capture(tool.paste, tool.paste_args + selection).try { |bytes| String.new(bytes) }
      end

      private def self.capture(command : String, args : Array(String)) : Bytes?
        output = IO::Memory.new
        status = Process.run(command, args, input: Process::Redirect::Close, output: output,
          error: Process::Redirect::Close)
        output.to_slice if status.success?
      end

      # The programs stay in the background to serve what they hold, so nothing may wait for their output to end.
      private def self.feed(command : String, args : Array(String), bytes : Bytes) : Bool
        Process.run(command, args, input: IO::Memory.new(bytes), output: Process::Redirect::Close,
          error: Process::Redirect::Close).success?
      end
    end
  end
end

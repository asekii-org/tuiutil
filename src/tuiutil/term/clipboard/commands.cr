require "base64"

module TUIUtil
  # Reads and writes the system clipboard, through the desktop's clipboard
  # program or else through the terminal.
  #
  # Text goes everywhere. `.read_cmd`, `.types_cmd` and `.write_cmd` handle any
  # MIME type, in terminals that speak kitty's clipboard protocol; elsewhere
  # their answer has the error `ENOSYS`. Each sends a `Request`, which a model
  # that runs other models passes on to the program.
  module Clipboard
    # Sequence that asks the terminal for its clipboard.
    ASK = "\e]52;c;?\a"

    private WRITE_COMMANDS = {
      {"wl-copy", [] of String},
      {"xclip", ["-in", "-selection", "clipboard"]},
      {"xsel", ["--input", "--clipboard"]},
      {"pbcopy", [] of String},
    }

    private READ_COMMANDS = {
      {"wl-paste", ["--no-newline"]},
      {"xclip", ["-out", "-selection", "clipboard"]},
      {"xsel", ["--output", "--clipboard"]},
      {"pbpaste", [] of String},
    }

    # One at a time keeps a paste from reading before an earlier copy lands.
    @@lock = Mutex.new

    # Returns the clipboard's text, or `nil` when no clipboard program gives it.
    def self.read : String?
      @@lock.synchronize do
        READ_COMMANDS.each do |command, args|
          next unless Process.find_executable(command)
          output = IO::Memory.new
          status = Process.run(command, args, input: Process::Redirect::Close,
            output: output, error: Process::Redirect::Close)
          return output.to_s if status.success?
        end
      end
      nil
    end

    # Writes *text* with a clipboard program and returns whether one took it.
    def self.write(text : String) : Bool
      @@lock.synchronize do
        WRITE_COMMANDS.each do |command, args|
          next unless Process.find_executable(command)
          status = Process.run(command, args, input: IO::Memory.new(text),
            output: Process::Redirect::Close, error: Process::Redirect::Close)
          return true if status.success?
        end
      end
      false
    end

    # Copies *text*, through the terminal when no clipboard program takes it.
    def self.copy(text : String) : Nil
      return if write(text)
      File.open("/dev/tty", "w", &.print(osc52(text))) rescue nil
    end

    # Returns a command that copies *text*.
    def self.copy_cmd(text : String) : Cmd
      Cmd.new do
        copy(text)
        nil
      end
    end

    # Returns a command that sends the clipboard's text as a `ClipboardMsg`. It
    # asks the terminal when no clipboard program answers.
    def self.paste_cmd : Cmd
      Cmd.new do
        if text = read
          ClipboardMsg.new(text).as(Msg?)
        else
          AskClipboardMsg.new.as(Msg?)
        end
      end
    end

    # Returns a command that reads the data of *mimes*, all in one
    # `ClipboardDataMsg`. *primary* reads the primary selection instead.
    #
    # The terminal may ask the user first, so the answer can take long.
    def self.read_cmd(mimes : Enumerable(String), *, primary : Bool = false) : Cmd
      list = mimes.to_a
      request(&.read(list, primary))
    end

    # :ditto:
    def self.read_cmd(*mimes : String, primary : Bool = false) : Cmd
      read_cmd(mimes.to_a, primary: primary)
    end

    # Returns a command that asks for the MIME types on the clipboard, which
    # arrive as a `ClipboardTypesMsg`.
    def self.types_cmd(*, primary : Bool = false) : Cmd
      request(&.types(primary))
    end

    # Returns a command that puts *data*, text or bytes by MIME type, on the
    # clipboard. A `ClipboardWrittenMsg` tells how it went.
    #
    # ```
    # Clipboard.write_cmd({"text/html" => "<b>42</b>", "text/plain" => "42"})
    # ```
    def self.write_cmd(data : Hash(String, _), *, primary : Bool = false) : Cmd
      bytes = data.transform_values(&.to_slice.as(Bytes))
      request(&.write(bytes, primary))
    end

    private def self.request(&action : Client ->) : Cmd
      Cmd.new { Request.new(action).as(Msg?) }
    end

    # Returns the sequence that makes a terminal copy *text*.
    def self.osc52(text : String) : String
      "\e]52;c;#{Base64.strict_encode(text)}\a"
    end

    # Returns the text in *body*, a terminal's answer without its introducer and
    # terminator (`52;c;…`), or `nil` when it holds no clipboard text.
    def self.parse(body : String) : String?
      parts = body.split(';', 3)
      return unless parts.size == 3 && parts[0] == "52" && parts[2] != "?"
      Base64.decode_string(parts[2]).scrub
    rescue Base64::Error
      nil
    end
  end
end

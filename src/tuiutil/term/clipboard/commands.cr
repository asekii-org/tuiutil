require "base64"

module TUIUtil
  # Reads and writes the system clipboard, through the desktop's clipboard
  # program or else through the terminal.
  #
  # Text goes everywhere. `.read_cmd`, `.types_cmd` and `.write_cmd` handle any
  # MIME type, through terminals that speak kitty's clipboard protocol and
  # elsewhere through the desktop's clipboard program. Without either their
  # answer has the error `ENOSYS`. Each sends a `Request`, which a model that
  # runs other models passes on to the program.
  module Clipboard
    # Sequence that asks the terminal for its clipboard.
    ASK = "\e]52;c;?\a"

    private TEXT = "text/plain"
    # The names text goes by in a list of types, besides `text/plain` with parameters; those that promise UTF-8 first.
    private TEXT_NAMES = {"text/plain;charset=utf-8", "UTF8_STRING", TEXT, "STRING", "TEXT"}

    # Returns the clipboard's text, or `nil` when no clipboard program gives it.
    def self.read : String?
      Desktop.text
    end

    # Writes *text* with a clipboard program and returns whether one took it.
    def self.write(text : String) : Bool
      Desktop.write(text)
    end

    # Returns whether *mime* names plain text.
    # :nodoc:
    def self.text?(mime : String) : Bool
      TEXT_NAMES.includes?(mime) || mime.starts_with?("text/plain;")
    end

    # Returns the name under which *types* offers *mime*, or nil. Plain text goes by several.
    # :nodoc:
    def self.offered(mime : String, types : Array(String)) : String?
      return mime if types.includes?(mime) && mime != TEXT
      return unless mime == TEXT
      TEXT_NAMES.find { |name| types.includes?(name) } || types.find { |type| text?(type) }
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
    # clipboard. A `ClipboardWrittenMsg` tells how it went. Clipboard programs
    # take only one type, the first, so put the most useful one there.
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

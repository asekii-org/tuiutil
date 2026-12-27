require "base64"

module TUIUtil
  # Carries text read from the clipboard.
  class ClipboardMsg < Msg
    getter text : String

    def initialize(@text : String)
    end
  end

  # Asks the terminal for its clipboard. `Program` sends the request, and the
  # answer arrives as a `ClipboardMsg`. Many terminals refuse and stay silent.
  class AskClipboardMsg < Msg
    include HostRequest
  end

  # Reads and writes the system clipboard, through the desktop's clipboard
  # program or else through the terminal.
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

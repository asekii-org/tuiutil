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

  # Carries clipboard data asked for with `Clipboard.read_cmd`, or pasted into a program that takes `pastes`.
  class ClipboardDataMsg < Msg
    # The data by MIME type; types the clipboard does not have are missing.
    getter data : Hash(String, Bytes)
    # The POSIX name of what went wrong, such as `EPERM` for a refusal or `ENOSYS` for a terminal that cannot do it,
    # or nil.
    getter error : String?
    # Whether the user pasted it, rather than the program asked for it.
    getter? pasted : Bool

    def initialize(@data = {} of String => Bytes, @error : String? = nil, *, @pasted : Bool = false)
    end

    # Returns the data of type *mime*, or nil.
    def []?(mime : String) : Bytes?
      @data[mime]?
    end

    # Returns the data of type *mime* as text, or nil.
    def text(mime : String = "text/plain") : String?
      self[mime]?.try { |bytes| String.new(bytes).scrub }
    end
  end

  # Carries the MIME types on the clipboard, asked for with `Clipboard.types_cmd`.
  class ClipboardTypesMsg < Msg
    getter mimes : Array(String)
    # The POSIX name of what went wrong, or nil.
    getter error : String?

    def initialize(@mimes = [] of String, @error : String? = nil)
    end

    # Returns whether the clipboard has *mime*.
    def offers?(mime : String) : Bool
      @mimes.includes?(mime)
    end
  end

  # Tells how a write with `Clipboard.write_cmd` went.
  class ClipboardWrittenMsg < Msg
    # The POSIX name of what went wrong, or nil when the data is on the clipboard.
    getter error : String?

    def initialize(@error : String? = nil)
    end
  end

  module Clipboard
    # Asks the program to talk to the terminal about its clipboard.
    class Request < Msg
      include HostRequest

      # :nodoc:
      def initialize(@action : Client ->)
      end

      # Carries the request out; *client* gets the answer.
      def perform(client : Client) : Nil
        @action.call(client)
      end
    end

    # What the terminal said about its clipboard, `52;…` or `5522;…` without introducer and terminator.
    # :nodoc:
    class Report < Msg
      getter body : String

      def initialize(@body : String)
      end
    end
  end
end

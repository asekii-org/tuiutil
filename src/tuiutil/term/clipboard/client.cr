require "base64"
require "random/secure"

module TUIUtil
  module Clipboard
    # Holds one terminal's side of the clipboard: kitty's clipboard protocol (OSC 5522) where the terminal speaks it,
    # and OSC 52 for text elsewhere.
    #
    # `Session` owns it and `Program` uses it for the commands of `Clipboard`; a loop over `Session#each_message` calls
    # it directly. Answers arrive as messages.
    class Client
      # The private mode for paste events, which also tells whether the terminal speaks the protocol.
      MODE       = 5522
      PASTES_ON  = "\e[?5522h"
      PASTES_OFF = "\e[?5522l"

      # Bytes in one packet. The terminal joins the base64 of all packets of a type, so only the last may be padded:
      # this has to be a multiple of 3.
      private CHUNK_SIZE = 3072

      private TEXT = "text/plain"
      # The names text goes by in a list of types, besides `text/plain` with parameters.
      private TEXT_NAMES = {TEXT, "UTF8_STRING", "STRING", "TEXT"}
      # Stands for the list of types. Reading it alone needs no permission.
      private TYPES = "."
      # Terminals honor the password of a paste only together with a name.
      private PASTE_NAME = "Paste event"

      private enum Purpose
        Text
        Data
        Types
        Write
        Paste
      end

      # A request the terminal has not finished answering.
      private class Exchange
        getter purpose : Purpose
        getter data = {} of String => IO::Memory

        def initialize(@purpose : Purpose)
        end

        def add(mime : String, bytes : Bytes) : Nil
          (@data[mime] ||= IO::Memory.new).write(bytes)
        end

        def bytes : Hash(String, Bytes)
          @data.transform_values(&.to_slice)
        end

        def text(mime : String) : String
          @data[mime]?.try { |io| String.new(io.to_slice).scrub } || ""
        end
      end

      # A paste event being read.
      private class Offer
        getter? primary : Bool
        getter password : String
        getter types = IO::Memory.new

        def initialize(@primary : Bool, @password : String)
        end
      end

      # Whether there is a terminal to talk to.
      @connected = false
      # Whether the terminal speaks OSC 5522, nil until it was asked.
      @supported : Bool? = nil
      # What waits to learn that.
      @waiting = [] of Proc(Bool, Nil)
      @exchanges = {} of String => Exchange
      @offer : Offer? = nil
      # Whether an answer to `ASK` is due; others are dropped.
      @asked = false
      @answers = Deque(Msg).new
      # Ids and the password last as long as the client, so that a late answer to another one matches nothing and the
      # user can allow the program for good.
      @prefix : String = Random::Secure.hex(4)
      @password : String = Random::Secure.hex(16)
      @count = 0

      # :nodoc:
      def initialize(@output : IO, @queries : Queries, *, @pastes : Array(String) = [] of String,
                     @name : String = File.basename(PROGRAM_NAME))
      end

      # Asks for the clipboard's text; it comes as a `ClipboardMsg`, or not at all when the terminal refuses.
      def ask : Nil
        when_known do |supported|
          if supported
            request(:text, [TEXT])
          elsif @connected
            @asked = true
            @output << ASK
            @output.flush
          end
        end
      end

      # Asks for the data of *mimes*, which comes as one `ClipboardDataMsg`. *primary* reads the primary selection.
      def read(mimes : Array(String), primary : Bool = false) : Nil
        unless valid?(mimes)
          @answers << ClipboardDataMsg.new(error: "EINVAL")
          return
        end
        when_known do |supported|
          if supported
            request(:data, mimes, primary)
          else
            @answers << ClipboardDataMsg.new(error: "ENOSYS")
          end
        end
      end

      # Asks which types there are; they come as a `ClipboardTypesMsg`.
      def types(primary : Bool = false) : Nil
        when_known do |supported|
          if supported
            request(:types, [TYPES], primary)
          else
            @answers << ClipboardTypesMsg.new(error: "ENOSYS")
          end
        end
      end

      # Replaces the clipboard with *data*, by MIME type; a `ClipboardWrittenMsg` tells how it went.
      def write(data : Hash(String, Bytes), primary : Bool = false) : Nil
        unless valid?(data.keys)
          @answers << ClipboardWrittenMsg.new("EINVAL")
          return
        end
        when_known do |supported|
          if supported
            send_write(data, primary)
          else
            @answers << ClipboardWrittenMsg.new("ENOSYS")
          end
        end
      end

      # Returns whether answers are outstanding, apart from one to OSC 52, which many terminals never give.
      def pending? : Bool
        !@waiting.empty? || !@exchanges.empty?
      end

      # Returns the next message for the model, if there is one.
      # :nodoc:
      def take : Msg?
        @answers.shift?
      end

      # :nodoc:
      def announce : Nil
        @connected = true
        @output << PASTES_ON unless @pastes.empty?
      end

      # Stops paste events. Answers may still be outstanding.
      # :nodoc:
      def withdraw : Nil
        @output << PASTES_OFF unless @pastes.empty?
      end

      # Ends every request the terminal has not answered as timed out, and drops those it was not sent.
      # :nodoc:
      def give_up : Nil
        @waiting.clear
        exchanges, @exchanges = @exchanges, {} of String => Exchange
        exchanges.each_value { |exchange| finish(exchange, "ETIMEDOUT") }
      end

      # Drops what is open and what is known of the terminal, which may be another one next time.
      # :nodoc:
      def forget : Nil
        @connected = false
        @supported = nil
        @waiting.clear
        @exchanges.clear
        @offer = nil
        @asked = false
      end

      # Takes one report in; `#take` returns what the model should hear of it.
      # :nodoc:
      def receive(body : String) : Nil
        return receive_text(body) if body.starts_with?("52;")
        parts = body.split(';', 3)
        return unless parts[0] == "5522" && (metadata = parts[1]?)
        payload = parts[2]? || ""
        keys = parse_keys(metadata)
        if id = keys["id"]?
          receive_answer(id, keys, payload)
        elsif keys["type"]? == "read" && !@pastes.empty?
          # Only paste events come unasked, and so without an id.
          receive_offer(keys, payload)
        end
      end

      private def receive_text(body : String) : Nil
        return unless @asked
        @asked = false
        Clipboard.parse(body).try { |text| @answers << ClipboardMsg.new(text) }
      end

      private def receive_answer(id : String, keys : Hash(String, String), payload : String) : Nil
        return unless exchange = @exchanges[id]?
        case status = keys["status"]?
        when "OK", nil
          # Data follows.
        when "DATA"
          exchange.add(decode(keys["mime"]?), Base64.decode(payload))
        else
          @exchanges.delete(id)
          finish(exchange, status == "DONE" ? nil : status)
        end
      rescue Base64::Error
        @exchanges.delete(id)
        finish(exchange, "EINVAL") if exchange
      end

      private def receive_offer(keys : Hash(String, String), payload : String) : Nil
        case keys["status"]?
        when "OK"
          @offer = Offer.new(keys["loc"]? == "primary", decode(keys["pw"]?))
        when "DATA"
          @offer.try(&.types.write(Base64.decode(payload)))
        when "DONE"
          offer, @offer = @offer, nil
          paste(offer) if offer
        else
          @offer = nil
        end
      rescue Base64::Error
        @offer = nil
      end

      # Reads the type of *offer* the program likes best, or else its text. The password works once, so there is only
      # one read.
      private def paste(offer : Offer) : Nil
        types = offer.types.to_s.scrub.split
        text = types.any? { |type| text?(type) }
        mime = @pastes.find { |wanted| types.includes?(wanted) || (wanted == TEXT && text) }
        mime ||= TEXT if text
        request(:paste, [mime], offer.primary?, PASTE_NAME, offer.password) if mime
      end

      private def finish(exchange : Exchange, error : String?) : Nil
        case exchange.purpose
        in .text?
          text = exchange.text(TEXT)
          @answers << ClipboardMsg.new(text) unless error || text.empty?
        in .data?
          @answers << ClipboardDataMsg.new(error ? {} of String => Bytes : exchange.bytes, error)
        in .types?
          @answers << ClipboardTypesMsg.new(error ? [] of String : exchange.text(TYPES).split, error)
        in .write?
          @answers << ClipboardWrittenMsg.new(error)
        in .paste?
          if error
            @answers << ClipboardDataMsg.new(error: error, pasted: true)
          elsif exchange.data.has_key?(TEXT)
            @answers << PasteMsg.new(exchange.text(TEXT))
          elsif !exchange.data.empty?
            @answers << ClipboardDataMsg.new(exchange.bytes, pasted: true)
          end
        end
      end

      # Calls *action* with whether the terminal speaks the protocol, once that is known.
      private def when_known(&action : Bool ->) : Nil
        return action.call(false) unless @connected
        supported = @supported
        return action.call(supported) unless supported.nil?
        @waiting << action
        return if @waiting.size > 1
        @queries.probe(MODE) do |state|
          @supported = state.supported?
          waiting, @waiting = @waiting, [] of Proc(Bool, Nil)
          waiting.each(&.call(state.supported?))
        end
      end

      private def request(purpose : Purpose, mimes : Array(String), primary : Bool = false, name : String = @name,
                          password : String = @password) : Nil
        send("type=read#{opening(purpose, primary, name, password)}", mimes.join(' ').to_slice)
        @output.flush
      end

      private def send_write(data : Hash(String, Bytes), primary : Bool) : Nil
        send("type=write#{opening(:write, primary, @name, @password)}")
        data.each do |mime, bytes|
          keys = "type=wdata:mime=#{Base64.strict_encode(mime)}"
          # Empty data takes a packet as well, or its type would be missing.
          loop do
            size = Math.min(CHUNK_SIZE, bytes.size)
            send(keys, bytes[0, size])
            bytes += size
            break if bytes.empty?
          end
        end
        send("type=wdata")
        @output.flush
      end

      # Opens an exchange and returns the keys that begin it.
      private def opening(purpose : Purpose, primary : Bool, name : String, password : String) : String
        id = "#{@prefix}-#{@count += 1}"
        @exchanges[id] = Exchange.new(purpose)
        String.build do |io|
          io << ":id=" << id
          io << ":loc=primary" if primary
          io << ":name=" << Base64.strict_encode(name) << ":pw=" << Base64.strict_encode(password)
        end
      end

      private def send(keys : String, payload : Bytes = Bytes.empty) : Nil
        @output << "\e]5522;" << keys
        unless payload.empty?
          @output << ';'
          Base64.strict_encode(payload, @output)
        end
        @output << "\e\\"
      end

      # Whether *mimes* names types that can stand in a list.
      private def valid?(mimes : Array(String)) : Bool
        !mimes.empty? && mimes.all? { |mime| !mime.empty? && mime.each_char.all? { |char| '!' <= char <= '~' } }
      end

      private def text?(mime : String) : Bool
        TEXT_NAMES.includes?(mime) || mime.starts_with?("text/plain;")
      end

      private def decode(value : String?) : String
        value ? Base64.decode_string(value).scrub : ""
      end

      private def parse_keys(metadata : String) : Hash(String, String)
        metadata.split(':').each_with_object({} of String => String) do |pair, keys|
          key, equals, value = pair.partition('=')
          keys[key] = value unless equals.empty?
        end
      end
    end
  end
end

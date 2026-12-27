require "base64"

module TUIUtil
  module DragDrop
    # :nodoc:
    # What the terminal said about a drag, `72;…` without introducer and terminator.
    class Report < Msg
      getter body : String

      def initialize(@body : String)
      end
    end

    # Holds one terminal's side of the protocol. `Session` owns it and `Program`
    # uses it for the commands of `DragDrop`; a loop over
    # `Session#each_message` calls it directly.
    #
    # Methods that return a message do so when the answer is known at once.
    class Client
      # Largest payload of one sequence, and the bytes that fill it as base64.
      private PAYLOAD_SIZE = 4096
      private CHUNK_SIZE   = 3072

      # Data up to this size goes out before the drag starts; more waits until the target asks.
      private EAGER_SIZE = 1 << 20

      private alias Keys = Hash(String, String)

      # The drag over the view.
      @over = false
      @dropped = false
      @mimes = [] of String
      @actions = DragAction::None
      @answer : {DragAction, Array(String)}? = nil
      # Data on its way, by the type's index counted from 1.
      @reads = {} of Int32 => IO::Memory

      # Keys of the chunked sequence being read, for chunks that leave them out, and its type list so far.
      @open : Keys? = nil
      @list = ""

      # The drag out of the program.
      @gesture = false
      @offer : Hash(String, Bytes)? = nil
      @likely = DragAction::Copy

      # :nodoc:
      def initialize(@output : IO, *, @drops : Bool = false, @drag_out : Bool = false)
      end

      # :nodoc:
      def enabled? : Bool
        @drops || @drag_out
      end

      # :nodoc:
      def announce : Nil
        send("t=a") if @drops
        send("t=o:x=1") if @drag_out
      end

      # :nodoc:
      def withdraw : Nil
        send("t=E:y=-1") if @offer
        send("t=A") if @drops
        send("t=o:x=2") if @drag_out
        forget_drag
        @open = nil
        @list = ""
        @gesture = false
        @offer = nil
      end

      # Agrees to a drop of *mimes*, or refuses when the source does not allow *action*.
      def accept(mimes : Array(String), action : DragAction = DragAction::Copy) : Nil
        allowed = action & @actions
        one = allowed.copy? ? DragAction::Copy : allowed
        answer(one, one.none? ? [] of String : mimes.select { |mime| plain?(mime) })
      end

      # Refuses a drop at the current place.
      def reject : Nil
        answer(DragAction::None, [] of String)
      end

      # Asks for dropped data; it comes later as a `DropDataMsg`.
      def read(mime : String) : Msg?
        return DropDataMsg.new(mime, error: "EPERM") unless @dropped
        index = @mimes.index(mime)
        return DropDataMsg.new(mime, error: "ENOENT") unless index
        return if @reads.has_key?(index + 1)
        @reads[index + 1] = IO::Memory.new
        send("t=r:x=#{index + 1}")
        nil
      end

      # Ends a drop, telling the source what was done with it.
      def finish(action : DragAction? = DragAction::Copy) : Nil
        return unless @dropped
        send("t=r:o=#{(action || DragAction::None).value}")
        forget_drag
      end

      # Drags *data*, by MIME type, out of the program.
      def start(data : Hash(String, Bytes), actions : DragAction = DragAction::Copy) : Msg?
        return DragEndMsg.new(error: "EPERM") unless @gesture
        @gesture = false
        if data.empty? || actions.none? || !data.each_key.all? { |mime| plain?(mime) }
          return DragEndMsg.new(error: "EINVAL")
        end
        @offer = data
        @likely = DragAction::Copy
        send("t=o:o=#{actions.value}", data.keys.join(' '))
        if data.sum(0_i64, &.[1].size) <= EAGER_SIZE
          data.each_value.with_index { |bytes, index| send_data("t=p:x=#{index}", bytes) }
        end
        send("t=P:x=-1")
        nil
      end

      # Calls off a drag out of the program.
      def cancel : Msg?
        return unless @offer
        @offer = nil
        send("t=E:y=-1")
        DragEndMsg.new
      end

      # :nodoc:
      # Takes one report in and returns what the model should hear of it.
      def receive(body : String) : Msg?
        parts = body.split(';', 3)
        return unless parts[0] == "72" && (metadata = parts[1]?)
        payload = parts[2]? || ""
        keys = parse_keys(metadata)
        more = keys["m"]? == "1"
        # A later chunk may carry nothing but `m`.
        keys = @open || return unless keys.has_key?("t")

        case keys["t"]
        when "m", "M" then receive_drag(keys, payload, more)
        when "r"      then receive_data(keys, payload, more)
        when "R"      then receive_read_error(keys, payload)
        when "o"      then receive_gesture(keys)
        when "e"      then receive_progress(keys)
        when "E"      then receive_start(payload)
        end
      end

      private def receive_drag(keys : Keys, payload : String, more : Bool) : Msg?
        @list += payload
        @open = more ? keys : nil
        return if more
        list, @list = @list, ""

        x, y = int(keys, "x"), int(keys, "y")
        # A new drag can come in before the last drop was finished.
        forget_drag if @dropped
        if x < 0 || y < 0
          return unless @over
          forget_drag
          return DragMsg.new(:left, -1, -1, own: own?)
        end

        @over = true
        # The types come only with the first event and when they change.
        @mimes = list.scrub.split unless list.empty?
        @actions = DragAction.new(int(keys, "o") & DragAction::All.value)
        @dropped = keys["t"] == "M"
        DragMsg.new(@dropped ? DragMsg::Kind::Dropped : DragMsg::Kind::Moved, x, y, @mimes, @actions, own: own?)
      end

      private def receive_data(keys : Keys, payload : String, more : Bool) : Msg?
        index = int(keys, "x")
        return unless (mime = @mimes[index - 1]?) && (data = @reads[index]?)
        # Data ends with an empty payload, not with the first chunk that lacks `m=1`.
        if more || !payload.empty?
          @open = keys
          data.write(Base64.decode(payload))
          return
        end
        @open = nil
        @reads.delete(index)
        DropDataMsg.new(mime, data.to_slice)
      rescue Base64::Error
        @reads.delete(index)
        DropDataMsg.new(mime, error: "EINVAL") if mime
      end

      private def receive_read_error(keys : Keys, payload : String) : Msg?
        index = int(keys, "x")
        return unless @reads.delete(index) && (mime = @mimes[index - 1]?)
        @open = nil
        DropDataMsg.new(mime, error: error_name(payload))
      end

      private def receive_gesture(keys : Keys) : Msg?
        return unless @drag_out
        @gesture = true
        DragGestureMsg.new(int(keys, "x"), int(keys, "y"))
      end

      private def receive_start(payload : String) : Msg?
        return if payload == "OK" || !@offer
        @offer = nil
        DragEndMsg.new(error: error_name(payload))
      end

      private def receive_progress(keys : Keys) : Msg?
        return unless offer = @offer
        case int(keys, "x")
        when 2
          @likely = DragAction.new(int(keys, "o") & DragAction::All.value)
        when 4
          @offer = nil
          return DragEndMsg.new if keys["y"]? == "1"
          return DragEndMsg.new(keys.has_key?("o") ? DragAction.new(int(keys, "o") & DragAction::All.value) : @likely)
        when 5
          index = int(keys, "y")
          if bytes = offer.values[index]?
            send_data("t=e:y=#{index}", bytes)
          else
            send("t=E:y=#{index}", "ENOENT")
          end
        end
        nil
      end

      private def answer(action : DragAction, mimes : Array(String)) : Nil
        return if !@over || @dropped || @answer == {action, mimes}
        @answer = {action, mimes}
        send("t=m:o=#{action.value}", mimes.join(' '))
      end

      private def own? : Bool
        !@offer.nil?
      end

      private def forget_drag : Nil
        @over = @dropped = false
        @mimes = [] of String
        @actions = DragAction::None
        @answer = nil
        @reads.clear
      end

      private def send_data(keys : String, bytes : Bytes) : Nil
        until bytes.empty?
          size = Math.min(CHUNK_SIZE, bytes.size)
          @output << "\e]72;" << keys << ":m=1;"
          Base64.strict_encode(bytes[0, size], @output)
          @output << "\e\\"
          bytes += size
        end
        send("#{keys}:m=0")
      end

      private def send(keys : String, payload : String = "") : Nil
        bytes = payload.to_slice
        while bytes.size > PAYLOAD_SIZE
          @output << "\e]72;" << keys << ":m=1;"
          @output.write(bytes[0, PAYLOAD_SIZE])
          @output << "\e\\"
          bytes += PAYLOAD_SIZE
        end
        @output << "\e]72;" << keys
        unless bytes.empty?
          @output << ';'
          @output.write(bytes)
        end
        @output << "\e\\"
        @output.flush
      end

      # Whether *mime* can stand in a list without breaking it or the sequence.
      private def plain?(mime : String) : Bool
        !mime.empty? && mime.each_char.all? { |char| '!' <= char <= '~' }
      end

      private def error_name(payload : String) : String
        name = payload.partition(':')[0].scrub
        name.empty? ? "EUNKNOWN" : name
      end

      private def parse_keys(metadata : String) : Keys
        metadata.split(':').each_with_object(Keys.new) do |pair, keys|
          key, equals, value = pair.partition('=')
          keys[key] = value unless equals.empty?
        end
      end

      private def int(keys : Keys, key : String) : Int32
        keys[key]?.try(&.to_i?) || 0
      end
    end
  end
end

require "base64"
require "random/secure"

module TUIUtil
  module Notifications
    # Holds one terminal's side of kitty's notification protocol (OSC 99), and shows title and text the older ways where
    # the terminal does not speak it.
    #
    # `Session` owns it and `Program` uses it for `TUIUtil.notify`; a loop over `Session#each_message` calls it directly.
    # Clicks arrive as messages.
    class Client
      # Bytes in one packet: at most 2048, and a multiple of 3 so that only the last is padded.
      private CHUNK_SIZE = 2046
      # Separates the labels of buttons.
      private BUTTON_SEPARATOR = '\u2028'
      # How long the desktop may take to show a notification; until then the terminal does not list it.
      private SETTLE = 1.second

      private record Shown, notification : Notification, at : Time::Instant

      # Whether there is a terminal to hear answers from.
      @connected = false
      # Whether the terminal speaks the protocol, nil until it was asked.
      @supported : Bool? = nil
      @waiting = [] of Proc(Bool, Nil)
      # Whether the terminal tells when a notification closes.
      @tracks = true
      # Whether the terminal is about to change hands, so that no one could take the answers of a new notification.
      @leaving = false
      # The notifications that can still report, by the id the terminal knows.
      @open = {} of String => Shown
      # Those whose close report is due.
      @closing = Set(String).new
      # The terminal's ids by those of the program. The random part keeps programs apart that share a terminal.
      @ids = {} of String => String
      @prefix : String = Random::Secure.hex(6)
      @count = 0
      @answers = Deque(Msg).new

      # Writes to *output*, or nowhere unless *enabled*.
      # :nodoc:
      def initialize(@output : IO, @queries : Queries, @enabled : Bool = true)
      end

      # Shows *notification*, in place of an earlier one with the same id.
      def show(notification : Notification) : Nil
        return unless @enabled
        when_known do |supported|
          if supported
            send_notification(notification)
          else
            @output << Notifications.basic(notification.text, notification.title)
          end
          @output.flush
        end
      end

      # Closes the notification with the id *id*, if it still shows.
      def close(id : String) : Nil
        return unless @enabled
        when_known do |supported|
          next unless supported && (key = @ids[id]?)
          send("i=#{key}:p=close")
          @output.flush
        end
      end

      # Returns whether answers are due that the terminal gives by itself.
      def pending? : Bool
        !@waiting.empty? || !@closing.empty?
      end

      # Returns the next message for the model, if there is one.
      # :nodoc:
      def take : Msg?
        @answers.shift?
      end

      # :nodoc:
      def announce : Nil
        @connected = true
        @leaving = false
      end

      # Closes what could still report, before the terminal changes hands.
      # :nodoc:
      def recall : Nil
        @leaving = true
        return if @open.empty? || !@connected || !@closing.empty?
        if @tracks
          @closing.concat(@open.each_key)
          # One that never showed, as the terminal has the focus, reports nothing.
          send("i=#{@prefix}:p=alive")
        end
        @open.each_key { |key| send("i=#{key}:p=close") }
        @open.clear unless @tracks
        @output.flush
      end

      # Stops waiting for close reports.
      # :nodoc:
      def give_up : Nil
        @closing.each { |key| @open.delete(key) }
        @closing.clear
      end

      # Drops what is open and what is known of the terminal, which may be another one next time.
      # :nodoc:
      def forget : Nil
        @connected = false
        @supported = nil
        @tracks = true
        @waiting.clear
        @open.clear
        @closing.clear
      end

      # Takes one report in; `#take` returns what the model should hear of it.
      # :nodoc:
      def receive(body : String) : Nil
        parts = body.split(';', 3)
        return unless parts[0] == "99" && (metadata = parts[1]?)
        payload = parts[2]? || ""
        keys = parse_keys(metadata)
        return unless key = keys["i"]?
        case keys["p"]?
        when nil     then receive_click(key, payload)
        when "close" then receive_close(key, payload)
        when "alive" then receive_alive(payload.split(',')) if key == @prefix
        when "?"     then @supported = true if key == @prefix
        end
      end

      # Forgets the notifications to close that do not show.
      private def receive_alive(live : Array(String)) : Nil
        now = Time.instant
        gone = @closing.reject do |key|
          live.includes?(key) || @open[key]?.try { |shown| now - shown.at < SETTLE }
        end
        gone.each do |key|
          @closing.delete(key)
          @open.delete(key)
        end
      end

      private def receive_click(key : String, payload : String) : Nil
        return unless notification = @open[key]?.try(&.notification)
        button = payload.to_i?.try { |number| notification.buttons[number - 1]? if number > 0 }
        @answers << NotificationMsg.new(:clicked, notification.id, button)
      end

      private def receive_close(key : String, payload : String) : Nil
        @closing.delete(key)
        if payload == "untracked"
          @tracks = false
          return
        end
        return unless notification = @open.delete(key).try(&.notification)
        @answers << NotificationMsg.new(:closed, notification.id)
      end

      # Calls *action* with whether the terminal speaks the protocol, once that is known.
      private def when_known(&action : Bool ->) : Nil
        return action.call(false) unless @connected
        supported = @supported
        return action.call(supported) unless supported.nil?
        @waiting << action
        return if @waiting.size > 1
        # An answer sets `@supported` before the question ends.
        @queries.ask("\e]99;i=#{@prefix}:p=?;\e\\") do
          speaks = @supported ||= false
          waiting, @waiting = @waiting, [] of Proc(Bool, Nil)
          waiting.each(&.call(speaks))
        end
      end

      private def send_notification(notification : Notification) : Nil
        report = notification.report? && !@leaving
        key = key_for(notification.id)
        report ? (@open[key] = Shown.new(notification, Time.instant)) : @open.delete(key)

        # Terminals join the actions of all packets with the default ones, so each has to name them.
        common = "i=#{key}:a=#{report ? "" : "-"}report,#{notification.focus? ? "" : "-"}focus"
        title = notification.title
        # Icon names add up, so the rest goes out once, ahead of the parts.
        send("#{common}#{metadata(notification, report)}:d=0")
        send_part(common, "title", (title || notification.text).to_slice)
        send_part(common, "body", notification.text.to_slice) if title
        notification.image.try { |image| send_part(common, "icon", image) }
        if report && !notification.buttons.empty?
          send_part(common, "buttons", notification.buttons.join(BUTTON_SEPARATOR).to_slice)
        end
        send("#{common}:d=1")
      end

      private def metadata(notification : Notification, report : Bool) : String
        String.build do |io|
          io << ":c=1" if report
          io << ":u=" << notification.urgency.value unless notification.urgency.normal?
          io << ":o=" << notification.occasion.to_s.downcase unless notification.occasion.always?
          io << ":f=" << Base64.strict_encode(notification.app)
          notification.icon.try { |icon| io << ":n=" << Base64.strict_encode(icon) }
          notification.sound.try { |sound| io << ":s=" << Base64.strict_encode(sound) }
          notification.timeout.try { |timeout| io << ":w=" << timeout.total_milliseconds.to_i }
        end
      end

      private def key_for(id : String?) : String
        return new_key unless id
        @ids[id] ||= new_key
      end

      private def new_key : String
        "#{@prefix}-#{@count += 1}"
      end

      private def send_part(keys : String, type : String, bytes : Bytes) : Nil
        loop do
          size = Math.min(CHUNK_SIZE, bytes.size)
          send("#{keys}:d=0:e=1:p=#{type}", bytes[0, size])
          bytes += size
          break if bytes.empty?
        end
      end

      private def send(keys : String, payload : Bytes = Bytes.empty) : Nil
        @output << "\e]99;" << keys << ';'
        Base64.strict_encode(payload, @output) unless payload.empty?
        @output << "\e\\"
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

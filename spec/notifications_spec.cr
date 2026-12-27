require "./spec_helper"
require "vtutil/vt"

private alias Note = TUIUtil::Notification

private def b64(text : String | Bytes) : String
  Base64.strict_encode(text)
end

# A client whose terminal is the spec: it reads what was written and types the answers.
private class Wire
  getter client : TUIUtil::Notifications::Client
  getter queries : TUIUtil::Queries

  def initialize(connect = true)
    @output = IO::Memory.new
    @queries = TUIUtil::Queries.new(@output)
    @client = TUIUtil::Notifications::Client.new(@output, @queries)
    @parser = TUIUtil::InputParser.new
    @parser.expect_replies = true
    @client.announce if connect
  end

  # Returns what was written since the last call.
  def written : String
    @output.to_s.tap { @output.clear }
  end

  # Returns the packets written since the last call, as keys and payload.
  def packets : Array({String, String})
    written.scan(/\e\]99;([^;\e]*);([^\e]*)\e\\/).map { |match| {match[1], match[2]} }
  end

  def run(cmd : TUIUtil::Cmd) : Nil
    cmd.call.as(TUIUtil::Notifications::Request).perform(@client)
  end

  # Takes in what a terminal sends and returns what the model should hear.
  def feed(bytes : String | Bytes) : Array(TUIUtil::Msg)
    msgs = @parser.feed(bytes.to_slice, false).compact_map do |msg|
      case msg
      when TUIUtil::Queries::Reply then @queries.receive(msg)
      when TUIUtil::Notifications::Report
        @client.receive(msg.body)
        nil
      else msg
      end
    end
    while msg = @client.take
      msgs << msg
    end
    msgs
  end

  # Answers whether the terminal speaks the protocol.
  def speaks(yes = true) : Nil
    prefix = written.match!(/\e\]99;i=([^:]+):p=\?/)[1]
    feed("\e]99;i=#{prefix}:p=?;a=report,focus:c=1\e\\") if yes
    feed("\e[?62c")
  end
end

# Joins a `Wire` to an emulated terminal.
private class Desk
  getter wire = Wire.new
  getter terminal = VTUtil::Terminal.new(40, 10)
  getter notes = [] of VTUtil::Terminal::Notification

  def initialize
    @emulator = VTUtil::Emulator.new(@terminal)
    @terminal.on_event do |event|
      case event
      when VTUtil::Terminal::Event::Notification       then @notes << event.notification
      when VTUtil::Terminal::Event::NotificationClosed then event.notification.closed!
      end
    end
  end

  # Passes bytes between the two until both are silent.
  def talk : Array(TUIUtil::NotificationMsg)
    msgs = [] of TUIUtil::NotificationMsg
    loop do
      written = @wire.written
      @emulator.feed(written) unless written.empty?
      answer = @emulator.take_output
      return msgs if answer.empty?
      msgs.concat(@wire.feed(answer).map(&.as(TUIUtil::NotificationMsg)))
    end
  end

  def run(cmd : TUIUtil::Cmd) : Array(TUIUtil::NotificationMsg)
    @wire.run(cmd)
    talk
  end
end

describe TUIUtil::Notifications::Client do
  describe "in an emulated terminal" do
    it "shows everything a notification has" do
      desk = Desk.new
      text = "é" * 1500
      desk.run(TUIUtil.notify(Note.new(text, title: "Build; failed", id: "build", buttons: ["Show", "Retry"],
        urgency: :critical, occasion: :unfocused, icon: "error", sound: "silent", timeout: 1500.milliseconds,
        app: "spec", focus: false)))
      note = desk.notes.first
      note.title.should eq "Build; failed"
      note.body.should eq text
      note.buttons.should eq ["Show", "Retry"]
      note.urgency.critical?.should be_true
      note.occasion.unfocused?.should be_true
      note.timeout.should eq 1500.milliseconds
      note.app_name.should eq "spec"
      note.focus?.should be_false
    end

    it "tells of clicks and of closing" do
      desk = Desk.new
      desk.run(TUIUtil.notify(Note.new("hi", id: "a", buttons: ["Yes", "No"])))
      note = desk.notes.first
      note.activated(1)
      note.activated
      desk.talk.map { |msg| {msg.kind.to_s, msg.id, msg.button} }.should eq [{"Clicked", "a", "No"}, {"Clicked", "a", nil}]
      desk.run(TUIUtil.close_notification("a")).map(&.closed?).should eq [true]
      note.closed?.should be_true
    end

    it "replaces the notification of the same id" do
      desk = Desk.new
      2.times { |i| desk.run(TUIUtil.notify(Note.new("n#{i}", id: "a", report: true))) }
      desk.run(TUIUtil.notify(Note.new("other", id: "b", report: true)))
      first, second, other = desk.notes.map(&.id)
      first.should eq second
      other.should_not eq first
    end

    it "closes only what could still report before the terminal changes hands" do
      desk = Desk.new
      desk.run(TUIUtil.notify(Note.new("asks", report: true)))
      desk.run(TUIUtil.notify(Note.new("tells")))
      desk.wire.client.recall
      desk.wire.client.pending?.should be_true
      desk.talk.map(&.closed?).should eq [true]
      desk.wire.client.pending?.should be_false
      desk.notes.map(&.closed?).should eq [true, false]
    end
  end

  it "asks once whether the terminal speaks the protocol" do
    wire = Wire.new
    wire.written.should be_empty
    wire.run(TUIUtil.notify(Note.new("a")))
    wire.run(TUIUtil.notify(Note.new("b")))
    wire.client.pending?.should be_true
    wire.speaks
    wire.client.pending?.should be_false
    wire.packets.count { |keys, _| keys.ends_with?(":d=1") }.should eq 2
    wire.run(TUIUtil.notify(Note.new("c")))
    wire.written.should_not contain "p=?"
  end

  it "shows title and text the older way elsewhere" do
    wire = Wire.new
    wire.run(TUIUtil.notify(Note.new("text", title: "title", buttons: ["x"])))
    wire.speaks(false)
    wire.written.should eq "\e]777;notify;title;text\e\\"
    wire.run(TUIUtil.close_notification("x"))
    wire.written.should be_empty

    wire = Wire.new(connect: false)
    wire.run(TUIUtil.notify(Note.new("text")))
    wire.written.should eq "\e]9;text\e\\"
  end

  it "sends an image in packets that are padded only at the end" do
    wire = Wire.new
    image = Random.new(1).random_bytes(5000)
    wire.run(TUIUtil.notify(Note.new("a", image: image, icon: "info")))
    wire.speaks
    packets = wire.packets
    chunks = packets.select(&.[0].includes?("p=icon")).map(&.[1])
    chunks.size.should eq 3
    chunks[..-2].any?(&.includes?('=')).should be_false
    Base64.decode(chunks.join).should eq image
    # kitty adds up the icon names of all packets, and joins their actions with its defaults.
    packets.count(&.[0].includes?(":n=")).should eq 1
    packets.all?(&.[0].includes?(":a=-report,focus")).should be_true
  end

  it "ignores answers about notifications of others" do
    wire = Wire.new
    wire.run(TUIUtil.notify(Note.new("a", report: true)))
    wire.speaks
    wire.feed("\e]99;i=0;\e\\\e]99;i=other;1\e\\\e]99;i=other:p=close;\e\\\e]99;;\e\\").should be_empty
  end

  it "waits for a fresh notification that the terminal does not list yet" do
    wire = Wire.new
    wire.run(TUIUtil.notify(Note.new("a", report: true)))
    wire.speaks
    wire.written
    wire.client.recall
    prefix = wire.written.match!(/i=([^:]+):p=alive/)[1]
    wire.feed("\e]99;i=#{prefix}:p=alive;\e\\")
    wire.client.pending?.should be_true
    wire.client.give_up
    wire.client.pending?.should be_false
    wire.client.recall
    wire.written.should be_empty
  end

  it "does not wait where the terminal cannot tell of closing" do
    wire = Wire.new
    wire.run(TUIUtil.notify(Note.new("a", report: true)))
    wire.speaks
    key = wire.packets.last[0].match!(/i=([^:]+)/)[1]
    wire.feed("\e]99;i=#{key}:p=close;untracked\e\\").should be_empty
    wire.client.recall
    wire.client.pending?.should be_false
    wire.written.should eq "\e]99;i=#{key}:p=close;\e\\"
  end
end

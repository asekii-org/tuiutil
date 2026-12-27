require "./spec_helper"
require "vtutil"

private alias Action = TUIUtil::DragAction
private alias Host = VTUtil::DragAction
private alias DragDrop = TUIUtil::DragDrop

private TEXT = "text/plain"
private URIS = "text/uri-list"

# Joins a client to an emulated terminal, through the input parser.
private class Desk
  getter client : DragDrop::Client
  getter emulator : VTUtil::Emulator
  getter events = [] of VTUtil::DragEvent

  def initialize(drops = true, drag_out = true)
    @output = IO::Memory.new
    @client = DragDrop::Client.new(@output, drops: drops, drag_out: drag_out)
    @emulator = VTUtil::Emulator.new(VTUtil::Terminal.new(40, 10))
    @emulator.on_drag { |event| @events << event }
    @parser = TUIUtil::InputParser.new
    @parser.expect_drag_drop = true
    @client.announce
    flush
  end

  # Hands what the client wrote to the terminal.
  def flush : Nil
    written = @output.to_s
    @output.clear
    @emulator.feed(written)
  end

  # Carries a command out as the program does.
  def run(cmd : TUIUtil::Cmd) : TUIUtil::Msg?
    answer = cmd.call.as(DragDrop::Request).perform(@client)
    flush
    answer
  end

  # Returns what the model hears of the terminal's reports.
  def heard : Array(TUIUtil::Msg)
    @parser.feed(@emulator.take_output.to_slice).compact_map do |msg|
      @client.receive(msg.as(DragDrop::Report).body).as(TUIUtil::Msg?)
    end
  end

  def over(x = 1, y = 2, mimes = [TEXT, URIS], actions = Host::All) : Array(TUIUtil::Msg)
    @emulator.drag_over(x, y, x * 10, y * 10, mimes, actions)
    heard
  end

  def drop(x = 1, y = 2, mimes = [TEXT, URIS], actions = Host::All) : Array(TUIUtil::Msg)
    @emulator.drop(x, y, x * 10, y * 10, mimes, actions)
    heard
  end

  def gesture : Array(TUIUtil::Msg)
    @emulator.drag_gesture(2, 1, 20, 10)
    heard
  end
end

private def drag(kind : TUIUtil::DragMsg::Kind, x = 1, y = 2, own = false) : TUIUtil::DragMsg
  TUIUtil::DragMsg.new(kind, x, y, [TEXT], own: own)
end

describe TUIUtil::DragDrop do
  it "announces and withdraws what the program takes part in" do
    desk = Desk.new
    desk.emulator.accepts_drops?.should be_true
    desk.emulator.offers_drags?.should be_true
    desk.client.withdraw
    desk.flush
    desk.emulator.accepts_drops?.should be_false
    desk.emulator.offers_drags?.should be_false
  end

  it "stays silent when it is off" do
    desk = Desk.new(drops: false, drag_out: false)
    desk.client.enabled?.should be_false
    desk.emulator.accepts_drops?.should be_false
    desk.emulator.offers_drags?.should be_false
  end

  describe "a drag over the view" do
    it "tells position, types and actions" do
      desk = Desk.new
      msg = desk.over.first.as(TUIUtil::DragMsg)
      msg.moved?.should be_true
      {msg.x, msg.y}.should eq({1, 2})
      msg.mimes.should eq [TEXT, URIS]
      msg.actions.should eq Action::All
      msg.own?.should be_false
      msg.offers?(URIS).should be_true

      # The terminal leaves out types that did not change.
      desk.over(3, 4).first.as(TUIUtil::DragMsg).mimes.should eq [TEXT, URIS]
    end

    it "tells when it leaves" do
      desk = Desk.new
      desk.over
      desk.emulator.drag_leave
      desk.heard.first.as(TUIUtil::DragMsg).left?.should be_true
    end

    it "accepts once per answer and refuses actions the source lacks" do
      desk = Desk.new
      desk.over(actions: Host::Copy)
      2.times { desk.run(DragDrop.accept_cmd([URIS])) }
      desk.events.should eq [VTUtil::DropAccept.new([URIS], Host::Copy)] of VTUtil::DragEvent
      desk.run(DragDrop.accept_cmd([URIS], :move))
      desk.events.last.as(VTUtil::DropAccept).action.should eq Host::None
    end
  end

  describe "a drop" do
    it "reads data longer than one sequence and finishes" do
      desk = Desk.new
      desk.over
      desk.run(DragDrop.accept_cmd([TEXT]))
      desk.drop.first.as(TUIUtil::DragMsg).dropped?.should be_true

      desk.run(DragDrop.read_cmd(TEXT)).should be_nil
      desk.events.last.should eq VTUtil::DropRead.new(TEXT)
      long = "drag and drop " * 1000
      desk.emulator.drop_data(long.to_slice)
      heard = desk.heard
      heard.size.should eq 1
      data = heard.first.as(TUIUtil::DropDataMsg)
      data.mime.should eq TEXT
      data.text.should eq long
      data.error.should be_nil

      desk.run(DragDrop.finish_cmd)
      desk.events.last.should eq VTUtil::DropFinish.new(Host::Copy)
    end

    it "tells why data did not come" do
      desk = Desk.new
      desk.over
      desk.run(DragDrop.read_cmd(TEXT)).as(TUIUtil::DropDataMsg).error.should eq "EPERM"
      desk.run(DragDrop.accept_cmd([TEXT]))
      desk.drop
      desk.run(DragDrop.read_cmd("image/png")).as(TUIUtil::DropDataMsg).error.should eq "ENOENT"
      desk.run(DragDrop.read_cmd(TEXT))
      desk.emulator.drop_data(nil)
      desk.heard.first.as(TUIUtil::DropDataMsg).error.should eq "EIO"
    end
  end

  describe "a drag out of the program" do
    it "needs a gesture" do
      desk = Desk.new
      desk.run(DragDrop.start_cmd({TEXT => "hi"})).as(TUIUtil::DragEndMsg).error.should eq "EPERM"
    end

    it "sends small data ahead and tells what the target did" do
      desk = Desk.new
      gesture = desk.gesture.first.as(TUIUtil::DragGestureMsg)
      {gesture.x, gesture.y}.should eq({2, 1})
      desk.run(DragDrop.start_cmd({TEXT => "hi"}, Action::All)).should be_nil
      desk.events.last.should eq VTUtil::DragStart.new([TEXT], Host::All)
      desk.emulator.drag_started(true)
      desk.heard.should be_empty

      got = nil
      desk.emulator.drag_request(TEXT) { |bytes| got = bytes.try { |data| String.new(data) } }
      got.should eq "hi"

      desk.over.first.as(TUIUtil::DragMsg).own?.should be_true
      desk.emulator.drag_finished(false, Host::Move)
      desk.heard.last.as(TUIUtil::DragEndMsg).action.should eq Action::Move
    end

    it "sends large data when the target asks" do
      desk = Desk.new
      desk.gesture
      large = Bytes.new((1 << 20) + 1, 'x'.ord.to_u8)
      desk.run(DragDrop.start_cmd({TEXT => large}))
      desk.emulator.drag_started(true)
      size = nil
      desk.emulator.drag_request(TEXT) { |bytes| size = bytes.try(&.size) }
      size.should be_nil
      desk.heard.should be_empty
      desk.flush
      size.should eq large.size
    end

    it "tells of a refusal and of a cancelled drag" do
      desk = Desk.new
      desk.gesture
      desk.run(DragDrop.start_cmd({TEXT => "hi"}))
      desk.emulator.drag_started(false)
      desk.heard.first.as(TUIUtil::DragEndMsg).error.should eq "EPERM"

      desk.gesture
      desk.run(DragDrop.start_cmd({TEXT => "hi"}))
      desk.emulator.drag_started(true)
      desk.emulator.drag_finished(true)
      ended = desk.heard.last.as(TUIUtil::DragEndMsg)
      ended.action.should be_nil
      ended.error.should be_nil
    end

    it "can be called off" do
      desk = Desk.new
      desk.run(DragDrop.cancel_cmd).should be_nil
      desk.gesture
      desk.run(DragDrop.start_cmd({TEXT => "hi"}))
      desk.run(DragDrop.cancel_cmd).as(TUIUtil::DragEndMsg).action.should be_nil
    end
  end

  it "writes and reads lists of paths" do
    paths = ["/tmp/a b.txt", "/tmp/ü#1"]
    list = DragDrop.uri_list(paths)
    list.should start_with "file:///tmp/a%20b.txt\r\n"
    TUIUtil::DropDataMsg.new(URIS, list.to_slice).paths.should eq paths
    foreign = "# note\r\nhttps://example.org/\r\nfile://localhost/etc\r\nfile://other/etc\r\n"
    TUIUtil::DropDataMsg.new(URIS, foreign.to_slice).paths.should eq ["/etc"]
  end

  it "is read across input chunks, beside keys" do
    parser = TUIUtil::InputParser.new
    parser.expect_drag_drop = true
    parser.feed("\e]72;t=m:x=1".to_slice).should be_empty
    msgs = parser.feed(":y=2;text/plain\e\\x".to_slice)
    msgs.size.should eq 2
    msgs.first.as(DragDrop::Report).body.should eq "72;t=m:x=1:y=2;text/plain"
  end
end

describe TUIUtil::Drag do
  it "follows a drag from another window" do
    drag = TUIUtil::Drag(Symbol).new
    drag.handle(drag(:moved), :list).started?.should be_true
    drag.source.should be_nil
    drag.over.should eq :list
    drag.offer.should_not be_nil
    drag.handle(drag(:moved), :list).ignored?.should be_true
    drag.handle(drag(:moved, x: 5), :tree).moved?.should be_true
    drag.handle(drag(:dropped, x: 5), :tree).dropped?.should be_true
    drag.over.should eq :tree
  end

  it "ends when the drag leaves" do
    drag = TUIUtil::Drag(Symbol).new
    drag.handle(drag(:left, x: -1, y: -1), nil).ignored?.should be_true
    drag.handle(drag(:moved), :list)
    drag.handle(drag(:left, x: -1, y: -1), nil).cancelled?.should be_true
  end

  it "knows the source of a drag that began here" do
    drag = TUIUtil::Drag(Symbol).new
    drag.handle(TUIUtil::DragGestureMsg.new(1, 1), :list)
    drag.handle(drag(:moved, own: true), :tree).started?.should be_true
    drag.source.should eq :list
    drag.over.should eq :tree
  end
end

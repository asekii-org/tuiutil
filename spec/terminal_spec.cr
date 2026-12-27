require "./spec_helper"
require "vtutil/vt"
require "file_utils"

# Keys come from the controlling terminal, and suspending stops a whole process group. So these specs run their own
# binary again on a pty: with `VARIABLE` set it is one of the programs below instead of the specs.
private module App
  VARIABLE = "TUIUTIL_SPEC_APP"

  # Draws on STDERR, the pty, and reports what it receives on STDOUT, a pipe.
  class Model < TUIUtil::Model
    def init : TUIUtil::Cmd?
    end

    def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
      App.report(msg)
      return unless msg.is_a?(TUIUtil::KeyMsg)
      case msg.key.to_s
      when "q" then TUIUtil::QUIT
      when "z" then TUIUtil::SUSPEND
      end
    end

    def view : String
      "drawn"
    end
  end

  # Takes a drop of text and reports it.
  class DropModel < Model
    def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
      case msg
      when TUIUtil::DragMsg
        App.report("drag #{msg.kind} #{msg.x} #{msg.y}")
        return TUIUtil::DragDrop.read_cmd("text/plain") if msg.dropped?
        TUIUtil::DragDrop.accept_cmd(["text/plain"]) if msg.moved?
      when TUIUtil::DropDataMsg
        App.report("data #{msg.text}")
        TUIUtil::DragDrop.finish_cmd
      else
        super
      end
    end
  end

  # Shows a title and progress.
  class StatusModel < Model
    def init : TUIUtil::Cmd?
      TUIUtil.batch(TUIUtil.window_title("app"), TUIUtil.progress(40))
    end
  end

  # Reports the terminal's colors, and asks for a mode on "m".
  class QueryModel < Model
    def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
      case msg
      when TUIUtil::ColorsMsg
        App.report("colors #{msg.background.rgb} #{msg.text.try(&.rgb)} #{msg.dark? ? "dark" : "light"}")
      when TUIUtil::ModeMsg
        App.report("mode #{msg.mode} #{msg.state}")
      when TUIUtil::KeyMsg
        return TUIUtil.ask_mode(2026) if msg.to_s == "m"
        super
      else
        super
      end
    end
  end

  # Reads and writes the terminal's clipboard, and reports pastes.
  class ClipboardModel < Model
    def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
      case msg
      when TUIUtil::PasteMsg            then App.report("paste #{msg.text}")
      when TUIUtil::ClipboardMsg        then App.report("text #{msg.text}")
      when TUIUtil::ClipboardDataMsg    then App.report("data #{msg.text.inspect} #{msg.error.inspect}")
      when TUIUtil::ClipboardWrittenMsg then App.report("written #{msg.mimes} #{msg.error.inspect}")
      when TUIUtil::KeyMsg
        case msg.to_s
        when "r" then return TUIUtil::Clipboard.read_cmd("text/plain")
        when "w" then return TUIUtil::Clipboard.write_cmd({"text/plain" => "mine"})
        when "a" then return -> { TUIUtil::AskClipboardMsg.new.as(TUIUtil::Msg?) }
        end
        super
      else
        super
      end
    end
  end

  # Shows notifications and reports their answers.
  class NotifyModel < Model
    def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
      case msg
      when TUIUtil::NotificationMsg then App.report("#{msg.kind} #{msg.id} #{msg.button}")
      when TUIUtil::KeyMsg
        case msg.to_s
        when "n" then return TUIUtil.notify(TUIUtil::Notification.new("hi", id: "a", buttons: ["Yes", "No"]))
        when "p" then return TUIUtil.notify(TUIUtil::Notification.new("plain"))
        end
      end
      super
    end
  end

  # Reports what keys do.
  class KeysModel < Model
    def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
      case msg
      when TUIUtil::KeyReleaseMsg then App.report("up #{msg}")
      when TUIUtil::ModifierMsg   then App.report("modifier #{msg.modifier}")
      when TUIUtil::KeyMsg        then App.report("down #{msg} #{msg.release_follows?}")
      end
      super
    end
  end

  def self.report(line : String) : Nil
    STDOUT.puts line
    STDOUT.flush
  end

  def self.report(msg : TUIUtil::Msg) : Nil
    case msg
    when TUIUtil::FocusMsg  then report("focus #{msg.focused?}")
    when TUIUtil::KeyMsg    then report("key #{msg.key}")
    when TUIUtil::ResizeMsg then report("resize")
    end
  end

  def self.run(name : String) : Nil
    case name
    when "plain"     then TUIUtil::Program.new(Model.new).run
    when "focus"     then TUIUtil::Program.new(Model.new, focus: true).run
    when "drop"      then TUIUtil::Program.new(DropModel.new, alt_screen: true, drops: true).run
    when "status"    then TUIUtil::Program.new(StatusModel.new).run
    when "colors"    then TUIUtil::Program.new(QueryModel.new, colors: true).run
    when "keys"      then TUIUtil::Program.new(KeysModel.new, key_events: true).run
    when "clipboard" then TUIUtil::Program.new(ClipboardModel.new, pastes: ["image/png"]).run
    when "notify"    then TUIUtil::Program.new(NotifyModel.new).run
    when "query"
      TUIUtil::Session.open(STDERR, colors: true) do |session|
        report("open")
        session.each_message do |msg|
          report("colors #{msg.background.rgb}") if msg.is_a?(TUIUtil::ColorsMsg)
          session.stop if msg.is_a?(TUIUtil::KeyMsg) && msg.to_s == "q"
        end
      end
    when "typed"
      report("ready")
      until TUIUtil::Term.pending(STDIN) > 0
        sleep 2.milliseconds
      end
      TUIUtil::Program.new(Model.new).run
    when "session"
      TUIUtil::Session.open(STDERR) do |session|
        report("open")
        session.each_message do |msg|
          report(msg)
          session.stop if msg.is_a?(TUIUtil::KeyMsg) && msg.key.to_s == "q"
        end
      end
    when "raise"
      begin
        TUIUtil::Session.open(STDERR) do |session|
          report("open")
          session.each_message { raise "broken" }
        end
      rescue ex
        report("raised #{ex.message}")
      end
    else
      raise "no program #{name}"
    end
  end
end

if name = ENV[App::VARIABLE]?
  begin
    App.report("pid #{Process.pid}")
    App.run(name)
    App.report("done")
    # The terminal hangs up when its first process ends, so stay until the spec has looked at it.
    App.report("typed #{STDIN.gets.inspect}")
  rescue ex
    App.report("failed: #{ex.inspect_with_backtrace}")
    Process.exit(1)
  end
  Process.exit(0)
end

# One of the programs above, running on a pty of its own.
private class Screen
  # Runs the program as a job, and brings it back whenever it is stopped and a line is typed. A loop would not do:
  # bash leaves it when the job stops.
  JOB = <<-'BASH'
    resume() {
      [ "$1" -gt 128 ] || return
      echo stopped
      read -r _
      fg >/dev/null
      resume $?
    }
    "$0"
    resume $?
    echo ended
    BASH

  getter reports = [] of String
  getter process : Process
  getter pty : Xpty::UnixPty
  getter terminal = VTUtil::Terminal.new(40, 10)
  getter emulator : VTUtil::Emulator? = nil

  @written = IO::Memory.new

  # With *answers* a terminal emulator answers the program.
  #
  # The program finds other programs only in the directory *path*, and so not the desktop's clipboard.
  def self.open(name : String, *, job : Bool = false, answers : Bool = false, path : String = "/nonexistent",
                & : Screen ->) : Nil
    screen = new(name, job, answers, path)
    begin
      yield screen
    ensure
      screen.close
    end
  end

  def initialize(name : String, @job : Bool, answers : Bool, path : String)
    program = Process.executable_path || raise "no path to the spec binary"
    command, args = job ? {Process.find_executable("bash") || "bash", ["-mc", JOB, program]} : {program, [] of String}
    @pty = Xpty::UnixPty.new(40, 10)
    @process = @pty.spawn(command, args, env: {App::VARIABLE => name, "PATH" => path}, output: Process::Redirect::Pipe)
    if answers
      @emulator = VTUtil::Emulator.new(@terminal, VTUtil::Emulator::Options.new(read_clipboard: true)).tap(&.on_output { |bytes| type(String.new(bytes)) })
    end
    spawn { drain }
    spawn { collect }
  end

  def type(text : String) : Nil
    @pty.master.write(text.to_slice)
    @pty.master.flush
  end

  def written : String
    @written.to_s
  end

  def raw? : Bool
    raise IO::Error.from_errno("tcgetattr") unless LibC.tcgetattr(@pty.slave.fd, out mode) == 0
    mode.c_lflag & (LibC::ICANON | LibC::ECHO) == 0
  end

  def wait_report(line : String, count : Int32 = 1) : Nil
    wait("report #{line.inspect}") { @reports.count(line) >= count }
  end

  def wait_written(text : String, count : Int32 = 1) : Nil
    wait("output #{text.inspect}") { written.scan(text).size >= count }
  end

  def wait_raw(raw : Bool) : Nil
    wait(raw ? "raw mode" : "cooked mode") { raw? == raw }
  end

  def close : Nil
    kill_job if @job
    @process.signal(Signal::KILL) unless @process.terminated?
    @process.wait
    @pty.close
  end

  # A stopped program would outlive its shell. The shell reaps it before it reports the end, so until then the process
  # id is still the program's.
  private def kill_job : Nil
    return if @reports.includes?("ended")
    pid = @reports.find(&.starts_with?("pid ")) || return
    Process.signal(Signal::KILL, pid.lchop("pid ").to_i)
  rescue RuntimeError
    # It ended meanwhile.
  end

  private def wait(what : String, & : -> Bool) : Nil
    deadline = Time.instant + 5.seconds
    until yield
      fail "no #{what}; reports #{@reports}, output #{written.inspect}" if Time.instant > deadline
      sleep 2.milliseconds
    end
  end

  private def drain : Nil
    buffer = Bytes.new(4096)
    while (count = @pty.master.read(buffer)) > 0
      @written.write(buffer[0, count])
      @emulator.try(&.feed(buffer[0, count]))
    end
  rescue IO::Error
    # The pty closed.
  end

  private def collect : Nil
    @process.output.each_line { |line| @reports << line }
  rescue IO::Error
    # The process was closed.
  end
end

private def focus_messages(*reads : String) : Array(Bool)
  parser = TUIUtil::InputParser.new
  reads.to_a.flat_map { |read| parser.feed(read.to_slice, false) }.map(&.as(TUIUtil::FocusMsg).focused?)
end

describe "focus events" do
  it "reads gained and lost focus" do
    focus_messages("\e[I\e[O").should eq([true, false])
  end

  it "reads a report split over two reads" do
    focus_messages("\e[", "I").should eq([true])
  end

  it "reach the model of a program that asks for them" do
    Screen.open("focus") do |screen|
      screen.wait_written(TUIUtil::Session::FOCUS_ON)
      screen.type("\e[O\e[I")
      screen.wait_report("focus false")
      screen.wait_report("focus true")
      screen.type("q")
      screen.wait_report("done")
      screen.wait_written(TUIUtil::Session::FOCUS_OFF)
      screen.reports.select(&.starts_with?("focus")).should eq(["focus false", "focus true"])
    end
  end

  it "are not asked for by default" do
    Screen.open("plain") do |screen|
      screen.wait_written("drawn")
      screen.type("q")
      screen.wait_report("done")
      screen.wait_written("\e[?25h")
      screen.written.should_not contain(TUIUtil::Session::FOCUS_ON)
      screen.written.should_not contain(TUIUtil::Session::FOCUS_OFF)
    end
  end
end

describe "drag and drop" do
  it "reaches the model of a program that takes drops" do
    Screen.open("drop") do |screen|
      screen.wait_written("\e]72;t=a\e\\")
      screen.type("\e]72;t=m:x=1:y=2:o=1;text/plain\e\\")
      screen.wait_report("drag Moved 1 2")
      screen.wait_written("\e]72;t=m:o=1;text/plain\e\\")
      screen.type("\e]72;t=M:x=1:y=2:o=1;text/plain\e\\")
      screen.wait_written("\e]72;t=r:x=1\e\\")
      screen.type("\e]72;t=r:x=1:m=1;aGk=\e\\\e]72;t=r:x=1:m=0;\e\\")
      screen.wait_report("data hi")
      screen.wait_written("\e]72;t=r:o=1\e\\")
      screen.type("q")
      screen.wait_report("done")
      screen.wait_written("\e]72;t=A\e\\")
    end
  end

  it "is off by default" do
    Screen.open("plain") do |screen|
      screen.wait_written("drawn")
      screen.type("q")
      screen.wait_report("done")
      screen.wait_written("\e[?25h")
      screen.written.should_not contain("\e]72;")
    end
  end
end

describe "terminal queries" do
  it "tell the program the colors of a real emulator, and their changes" do
    Screen.open("colors", answers: true) do |screen|
      screen.wait_report("colors {0, 0, 0} {229, 229, 229} dark")
      screen.terminal.colors.foreground = "#102030"
      screen.terminal.colors.background = "#ffffff"
      screen.type("\e[?997;2n")
      screen.wait_report("colors {255, 255, 255} {16, 32, 48} light")
      screen.type("m")
      screen.wait_report("mode 2026 Reset")
      screen.type("q")
      screen.wait_report("done")
      screen.wait_written(TUIUtil::Queries::COLORS_OFF)
      screen.reports.count(&.starts_with?("colors")).should eq 2
    end
  end

  it "end without an answer" do
    Screen.open("colors") do |screen|
      screen.wait_written(TUIUtil::Queries::ASK_COLORS)
      screen.type("m")
      screen.wait_report("mode 2026 Unknown")
      screen.type("q")
      screen.wait_report("done")
      screen.reports.any?(&.starts_with?("colors")).should be_false
    end
  end

  {"colors", "query"}.each do |name|
    it "leave no answer to the shell when #{name == "query" ? "a session" : "a program"} ends early" do
      Screen.open(name) do |screen|
        screen.wait_written(TUIUtil::Queries::ASK_END)
        screen.type("q")
        sleep 50.milliseconds
        screen.reports.should_not contain "done"
        screen.type("\e]10;rgb:0/0/0\e\\\e]11;rgb:f/f/f\e\\\e[?62c")
        screen.wait_report("done")
        screen.type("\r")
        screen.wait_report(%(typed ""))
      end
    end
  end

  it "are asked again after a suspension" do
    Screen.open("colors", job: true, answers: true) do |screen|
      screen.wait_report("colors {0, 0, 0} {229, 229, 229} dark")
      screen.type("z")
      screen.wait_report("stopped")
      screen.wait_written(TUIUtil::Queries::COLORS_OFF)
      screen.terminal.colors.background = "#ffffff"
      screen.type("\r")
      screen.wait_report("colors {255, 255, 255} {229, 229, 229} light")
      screen.type("q")
      screen.wait_report("done")
      screen.type("\r")
      screen.wait_report("ended")
    end
  end

  it "are off by default" do
    Screen.open("plain") do |screen|
      screen.wait_written("drawn")
      screen.type("q")
      screen.wait_report("done")
      screen.written.should_not contain(TUIUtil::Queries::ASK_END)
      screen.written.should_not contain(TUIUtil::Queries::COLORS_ON)
    end
  end
end

describe "the terminal's clipboard" do
  it "is read, written and pasted from through a real emulator" do
    Screen.open("clipboard", answers: true) do |screen|
      copied = [] of String
      screen.terminal.on_event do |event|
        case event
        when VTUtil::Terminal::Event::ClipboardRead then event.reply.call("held".to_slice)
        when VTUtil::Terminal::Event::Clipboard     then copied << event.text
        end
      end
      screen.wait_written(TUIUtil::Clipboard::Client::PASTES_ON)
      screen.type("r")
      screen.wait_report(%(data "held" nil))
      screen.type("w")
      screen.wait_report(%(written ["text/plain"] nil))
      copied.should eq ["mine"]
      screen.type("a")
      screen.wait_report("text held")
      screen.emulator.try(&.paste("pasted"))
      screen.wait_report("paste pasted")
      screen.type("q")
      screen.wait_report("done")
      screen.wait_written(TUIUtil::Clipboard::Client::PASTES_OFF)
    end
  end

  it "is read with OSC 52 where the terminal speaks nothing else" do
    Screen.open("clipboard") do |screen|
      screen.wait_written("drawn")
      screen.type("a")
      screen.wait_written("\e[?5522$p")
      screen.type("\e[?5522;0$y\e[?62c")
      screen.wait_written(TUIUtil::Clipboard::ASK)
      screen.type("\e]52;c;aGk=\a")
      screen.wait_report("text hi")
      screen.type("r")
      screen.wait_report(%(data nil "ENOSYS"))
      screen.type("q")
      screen.wait_report("done")
    end
  end

  it "gets a copy through the desktop's program even when the program quits at once" do
    dir = File.tempname("tuiutil-spec")
    Dir.mkdir(dir)
    File.write(File.join(dir, "wl-paste"), "#!/bin/sh\nexit 1\n", perm: 0o755)
    File.write(File.join(dir, "wl-copy"), "#!/bin/sh\n/bin/sleep 0.1\n/bin/cat > \"${0%/*}/copied\"\n", perm: 0o755)
    Screen.open("clipboard", path: dir) do |screen|
      screen.wait_written("drawn")
      screen.type("w")
      screen.wait_written("\e[?5522$p")
      screen.type("q")
      sleep 20.milliseconds
      screen.type("\e[?5522;0$y\e[?62c")
      screen.wait_report("done")
      File.read(File.join(dir, "copied")).should eq "mine"
    end
  ensure
    FileUtils.rm_rf(dir) if dir
  end

  it "leaves no late answer to the shell" do
    Screen.open("clipboard") do |screen|
      screen.wait_written("drawn")
      screen.type("w")
      screen.wait_written("\e[?5522$p")
      screen.type("\e[?5522;2$y\e[?62c")
      screen.wait_written("\e]5522;type=wdata\e\\")
      screen.type("q")
      sleep 50.milliseconds
      screen.reports.should_not contain "done"
      id = screen.written.match!(/type=write:id=([^:]+)/)[1]
      screen.type("\e]5522;type=write:status=DONE:id=#{id}\e\\")
      screen.wait_report("done")
      screen.type("\r")
      screen.wait_report(%(typed ""))
    end
  end

  it "does not keep a program that ends without an answer" do
    Screen.open("clipboard") do |screen|
      screen.wait_written("drawn")
      screen.type("r")
      screen.wait_written("\e[?5522$p")
      screen.type("\e[?5522;2$y\e[?62c")
      screen.wait_written("type=read:id=")
      screen.type("q")
      screen.wait_report("done")
    end
  end

  it "takes pastes again after a suspension, which ends open requests" do
    Screen.open("clipboard", job: true) do |screen|
      screen.wait_written("drawn")
      screen.type("r")
      screen.wait_written("\e[?5522$p")
      screen.type("\e[?5522;2$y\e[?62c")
      screen.wait_written("type=read:id=")
      screen.type("z")
      screen.wait_report("stopped")
      screen.wait_written(TUIUtil::Clipboard::Client::PASTES_OFF)
      screen.type("\r")
      screen.wait_written(TUIUtil::Clipboard::Client::PASTES_ON, 2)
      screen.wait_report(%(data nil "ETIMEDOUT"))
      screen.type("q")
      screen.wait_report("done")
      screen.type("\r")
      screen.wait_report("ended")
    end
  end

  it "is left alone by default" do
    Screen.open("plain") do |screen|
      screen.wait_written("drawn")
      screen.type("q")
      screen.wait_report("done")
      screen.written.should_not contain("5522")
    end
  end
end

describe "notifications" do
  it "answer through a real emulator, and close when the program ends" do
    Screen.open("notify", answers: true) do |screen|
      notes = [] of VTUtil::Terminal::Notification
      screen.terminal.on_event do |event|
        case event
        when VTUtil::Terminal::Event::Notification       then notes << event.notification
        when VTUtil::Terminal::Event::NotificationClosed then event.notification.closed!
        end
      end
      screen.wait_written("drawn")
      screen.type("p")
      screen.type("n")
      screen.wait_written(":d=1;", 2)
      sleep 20.milliseconds
      notes.last.activated(1)
      screen.wait_report("Clicked a No")
      screen.type("q")
      screen.wait_report("done")
      notes.map(&.closed?).should eq [false, true]
      screen.type("\r")
      screen.wait_report(%(typed ""))
    end
  end

  it "keep no late report for the shell" do
    Screen.open("notify") do |screen|
      screen.wait_written("drawn")
      screen.type("n")
      screen.wait_written("p=?;")
      prefix = screen.written.match!(/i=([^:]+):p=\?/)[1]
      screen.type("\e]99;i=#{prefix}:p=?;a=report\e\\\e[?62c")
      screen.wait_written(":d=1;")
      screen.type("q")
      screen.wait_written(":p=close;")
      # The terminal does not list a notification the desktop has not shown yet.
      screen.type("\e]99;i=#{prefix}:p=alive;\e\\")
      sleep 50.milliseconds
      screen.reports.should_not contain "done"
      screen.type("\e]99;i=#{prefix}-1:p=close;\e\\")
      screen.wait_report("done")
      screen.type("\r")
      screen.wait_report(%(typed ""))
    end
  end

  it "close before a suspension, which the model hears of" do
    Screen.open("notify", job: true) do |screen|
      screen.wait_written("drawn")
      screen.type("n")
      screen.wait_written("p=?;")
      prefix = screen.written.match!(/i=([^:]+):p=\?/)[1]
      screen.type("\e]99;i=#{prefix}:p=?;a=report\e\\\e[?62c")
      screen.wait_written(":d=1;")
      screen.type("z")
      screen.wait_written(":p=close;")
      screen.type("\e]99;i=#{prefix}-1:p=close;\e\\")
      screen.wait_report("stopped")
      screen.type("\r")
      screen.wait_report("Closed a ")
      screen.type("q")
      screen.wait_report("done")
      screen.type("\r")
      screen.wait_report("ended")
    end
  end
end

describe "key events" do
  it "are asked for, and leave no release to the shell" do
    Screen.open("keys") do |screen|
      screen.wait_written(TUIUtil::Renderer::KITTY_EVENTS_ON)
      screen.wait_written("\e[?u")
      screen.type("\e[?31u\e[?62c")
      screen.type("\e[97;1;97u\e[97;1:3u")
      screen.wait_report("down a true")
      screen.wait_report("up a")
      screen.type("\e[113;1;113u")
      screen.wait_written(TUIUtil::Renderer::KITTY_OFF)
      screen.type("\e[113;1:3u\e[?62c")
      screen.wait_report("done")
      screen.type("\r")
      screen.wait_report(%(typed ""))
      screen.written.scan(TUIUtil::Renderer::KITTY_OFF).size.should eq 1
    end
  end

  it "are not promised by a terminal that stays silent" do
    Screen.open("keys") do |screen|
      screen.wait_written("drawn")
      screen.type("a")
      screen.wait_report("down a false")
      screen.type("q")
      screen.wait_report("done")
    end
  end

  it "come back after a suspension" do
    Screen.open("keys", job: true) do |screen|
      screen.wait_written("drawn")
      screen.type("z")
      screen.wait_report("stopped")
      screen.type("\r")
      screen.wait_written(TUIUtil::Renderer::KITTY_EVENTS_ON, 2)
      screen.type("q")
      screen.wait_report("done")
      screen.type("\r")
      screen.wait_report("ended")
      screen.written.scan(TUIUtil::Renderer::KITTY_OFF).size.should eq 2
    end
  end
end

describe "raw mode" do
  it "lasts as long as the session" do
    Screen.open("session") do |screen|
      screen.wait_report("open")
      screen.raw?.should be_true
      screen.type("q")
      screen.wait_report("done")
      screen.raw?.should be_false
    end
  end

  it "ends when the block raises" do
    Screen.open("raise") do |screen|
      screen.wait_report("open")
      screen.raw?.should be_true
      screen.type("x")
      screen.wait_report("raised broken")
      screen.raw?.should be_false
    end
  end

  it "delivers keys at once, control keys included" do
    Screen.open("session") do |screen|
      screen.wait_report("open")
      screen.type("a")
      screen.wait_report("key a")
      screen.type("\x03")
      screen.wait_report("key ctrl+c")
      screen.type("\x1a")
      screen.wait_report("key ctrl+z")
    end
  end

  it "keeps enter typed before it began" do
    Screen.open("typed") do |screen|
      screen.wait_report("ready")
      screen.raw?.should be_false
      screen.type("\r")
      screen.wait_report("key enter")
    end
  end
end

describe "suspending" do
  {
    "SUSPEND" => ->(screen : Screen) { screen.type("z") },
    "SIGTSTP" => ->(screen : Screen) { screen.pty.signal_foreground(Signal::TSTP); nil },
  }.each do |cause, suspend|
    it "gives the terminal back and takes it again after #{cause}" do
      Screen.open("focus", job: true) do |screen|
        screen.wait_written("drawn")
        screen.raw?.should be_true
        suspend.call(screen)

        screen.wait_report("stopped")
        screen.wait_written(TUIUtil::Session::FOCUS_OFF)
        screen.wait_written("\e[?25h")
        screen.raw?.should be_false
        resizes = screen.reports.count("resize")

        screen.type("\r")
        screen.wait_written(TUIUtil::Session::FOCUS_ON, 2)
        screen.wait_report("resize", resizes + 1)
        screen.wait_written("drawn", 2)
        screen.wait_raw(true)

        screen.type("a")
        screen.wait_report("key a")
        screen.type("q")
        screen.wait_report("done")
        screen.raw?.should be_false
        screen.type("\r")
        screen.wait_report("ended")
      end
    end
  end

  it "takes the title and progress back meanwhile, and at the end" do
    Screen.open("status", job: true) do |screen|
      title = "#{TUIUtil::Status::SAVE_TITLE}\e]2;app\e\\"
      screen.wait_written(title)
      screen.wait_written("\e]9;4;1;40\e\\")
      screen.type("z")
      screen.wait_report("stopped")
      screen.wait_written(TUIUtil::Status::RESTORE_TITLE)
      screen.wait_written(TUIUtil::Status::CLEAR_PROGRESS)
      screen.type("\r")
      screen.wait_written(title, 2)
      screen.wait_written("\e]9;4;1;40\e\\", 2)
      screen.wait_raw(true)
      screen.type("q")
      screen.wait_report("done")
      screen.wait_written(TUIUtil::Status::RESTORE_TITLE, 2)
      screen.wait_written(TUIUtil::Status::CLEAR_PROGRESS, 2)
      screen.type("\r")
      screen.wait_report("ended")
    end
  end

  it "works more than once" do
    Screen.open("focus", job: true) do |screen|
      screen.wait_written("drawn")
      screen.type("z")
      screen.wait_report("stopped")
      screen.type("\r")
      screen.wait_written(TUIUtil::Session::FOCUS_ON, 2)
      screen.wait_raw(true)
      screen.pty.signal_foreground(Signal::TSTP)
      screen.wait_report("stopped", 2)
      screen.wait_written(TUIUtil::Session::FOCUS_OFF, 2)
      screen.raw?.should be_false
      screen.type("\r")
      screen.wait_written(TUIUtil::Session::FOCUS_ON, 3)
      screen.wait_raw(true)
      screen.type("q")
      screen.wait_report("done")
      screen.type("\r")
      screen.wait_report("ended")
    end
  end
end

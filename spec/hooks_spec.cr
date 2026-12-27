require "./spec_helper"
require "xpty"

private class Note < TUIUtil::Msg
  getter text : String

  def initialize(@text : String)
  end
end

# Logs what it is told, and quits on the note "quit".
private class Logger < TUIUtil::Model
  getter log : Array(String)

  def initialize(@log : Array(String), &@start : -> TUIUtil::Cmd?)
  end

  def init : TUIUtil::Cmd?
    @log << "init"
    @start.call
  end

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    case msg
    when TUIUtil::ResizeMsg then @log << "resize"
    when Note
      @log << msg.text
      raise "update failed" if msg.text == "raise"
      sleep 2.milliseconds if msg.text == "slow"
      return TUIUtil::QUIT if msg.text == "quit"
    end
    nil
  end

  def view : String
    "view"
  end
end

# Shows the last note.
private class Changing < TUIUtil::Model
  @text = "first"

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    @text = msg.text if msg.is_a?(Note)
    nil
  end

  def view : String
    @text
  end
end

private def note(text : String) : TUIUtil::Cmd
  -> { Note.new(text).as(TUIUtil::Msg?) }
end

# Runs a program that starts with *cmd*, after the block added its hooks.
private def run(log : Array(String), cmd : TUIUtil::Cmd?, & : TUIUtil::Program ->) : Nil
  reader, writer = IO.pipe
  program = TUIUtil::Program.new(Logger.new(log) { cmd }, output: writer, input: false, timeout: 5.seconds)
  yield program
  program.run
ensure
  writer.try(&.close)
  reader.try(&.close)
end

describe "TUIUtil::Program hooks" do
  it "calls the start and stop hooks around the model" do
    log = [] of String
    run(log, note("quit")) do |program|
      program.on_start { log << "start 1" }
      program.on_start { log << "start 2" }
      program.on_stop { log << "stop" }
    end
    log.first(3).should eq ["start 1", "start 2", "init"]
    log.last(2).should eq ["quit", "stop"]
  end

  it "gives the size to the resize hook before the model" do
    log = [] of String
    sizes = [] of {Int32, Int32}
    run(log, note("quit")) do |program|
      program.on_resize do |width, height|
        sizes << {width, height}
        log << "hook"
      end
    end
    sizes.size.should eq 1
    sizes[0][0].should be > 0
    log.index!("hook").should eq log.index!("resize") - 1
  end

  it "replaces and drops messages in the order of the hooks" do
    log = [] of String
    cmd = TUIUtil.batch(note("drop"), note("rename"))
    run(log, cmd) do |program|
      program.before_update { |msg| msg.is_a?(Note) && msg.text == "drop" ? nil : msg }
      program.before_update do |msg|
        log << "second saw drop" if msg.is_a?(Note) && msg.text == "drop"
        msg.is_a?(Note) && msg.text == "rename" ? Note.new("quit").as(TUIUtil::Msg?) : msg
      end
    end
    log.should contain "quit"
    log.should_not contain "drop"
    log.should_not contain "rename"
    log.should_not contain "second saw drop"
  end

  it "calls the render hook for the first frame and after updates" do
    log = [] of String
    frames = 0
    run(log, nil) do |program|
      program.after_render do
        frames += 1
        program.send(Note.new("quit")) if log.includes?("resize")
      end
    end
    # The first frame and the one for the size; quitting draws no further one.
    frames.should eq 2
  end

  it "draws messages that wait together once" do
    log = [] of String
    seen = [] of Int32
    run(log, nil) do |program|
      program.on_start { 40.times { program.send(Note.new("fast")) } }
      program.after_render do
        seen << log.count("fast")
        program.send(Note.new("quit")) if seen.last == 40
      end
    end
    seen.first.should eq 0
    seen.last.should eq 40
    # Two, or a few on a machine that stalls.
    seen.size.should be < 6
  end

  it "keeps drawing while messages keep coming" do
    log = [] of String
    seen = [] of Int32
    run(log, nil) do |program|
      program.on_start do
        50.times { program.send(Note.new("slow")) }
        program.send(Note.new("quit"))
      end
      program.after_render { seen << log.count("slow") }
    end
    log.count("slow").should eq 50
    seen.count { |count| 0 < count < 50 }.should be >= 2
  end

  it "reports an error of the model after the terminal is restored, then raises it" do
    log = [] of String
    expect_raises(Exception, "update failed") do
      run(log, note("raise")) do |program|
        program.on_stop { log << "stop" }
        program.on_error { |error| log << "error: #{error.message}" }
      end
    end
    log.last(2).should eq ["stop", "error: update failed"]
  end

  it "reports an error of a command" do
    log = [] of String
    cmd = -> : TUIUtil::Msg? { raise "command failed" }
    expect_raises(Exception, "command failed") do
      run(log, cmd) { |program| program.on_error { |error| log << "error: #{error.message}" } }
    end
    log.last.should eq "error: command failed"
  end

  it "does not report an interrupt as an error" do
    log = [] of String
    expect_raises(TUIUtil::Aborted) do
      run(log, TUIUtil::INTERRUPT) do |program|
        program.on_stop { log << "stop" }
        program.on_error { log << "error" }
      end
    end
    log.last.should eq "stop"
  end
end

# Runs a program on a 40x10 terminal until it is interrupted and returns what it wrote.
private def written(cmd : TUIUtil::Cmd?, model : TUIUtil::Model = Logger.new([] of String) { cmd },
                    & : TUIUtil::Program ->) : String
  pty = Xpty::UnixPty.new(40, 10)
  program = TUIUtil::Program.new(model, output: pty.slave, input: false, timeout: 5.seconds)
  yield program
  expect_raises(TUIUtil::Aborted) { program.run }
  # A device status request nobody answers marks the end of the output.
  pty.slave << "\e[5n"
  pty.slave.flush
  text = IO::Memory.new
  buffer = Bytes.new(4096)
  until text.to_s.ends_with?("\e[5n")
    count = pty.master.read(buffer)
    break if count == 0
    text.write(buffer[0, count])
  end
  text.to_s
ensure
  pty.try(&.close)
end

describe "TUIUtil::Program drawing" do
  it "draws what changed before it prints above" do
    text = written(nil, Changing.new) do |program|
      # All three wait when the loop begins.
      program.on_start do
        program.send(Note.new("changed"))
        program.send(TUIUtil::PrintMsg.new("printed"))
        program.send(TUIUtil::InterruptMsg.new)
      end
    end
    text.index!("changed").should be < text.index!("printed")
  end

  it "draws an unchanged view once at the start" do
    written(TUIUtil::INTERRUPT) { }.scan("view").size.should eq 1
  end

  it "draws an unchanged view again after a resize to the same size" do
    sizes = 0
    text = written(nil) do |program|
      program.on_resize do
        sizes += 1
        if sizes == 1
          Process.signal(Signal::WINCH, Process.pid)
        else
          spawn { program.send(TUIUtil::InterruptMsg.new) }
        end
      end
    end
    text.scan("view").size.should eq 2
  end
end

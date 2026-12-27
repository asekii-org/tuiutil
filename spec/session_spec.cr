require "./spec_helper"

# Returns what the block wrote to a session's output.
private def written(& : IO::FileDescriptor ->) : String
  reader, writer = IO.pipe
  yield writer
  writer.close
  reader.gets_to_end
ensure
  writer.try(&.close)
  reader.try(&.close)
end

describe TUIUtil::Session do
  it "draws inside the block and shows the cursor again after it" do
    held = nil
    output = written do |io|
      TUIUtil::Session.open(io, input: false) do |session|
        held = session
        session.started?.should be_true
        session.renderer.render("frame")
      end
    end
    held.try(&.started?).should be_false
    output.should contain "frame"
    output.index("\e[?25l").should_not be_nil
    (output.rindex("\e[?25h") || -1).should be > (output.index("frame") || 0)
  end

  it "restores the terminal when the block raises" do
    output = written do |io|
      expect_raises(Exception, "broken") do
        TUIUtil::Session.open(io, input: false, alt_screen: true) { raise "broken" }
      end
    end
    output.should contain "\e[?1049h"
    output.should contain "\e[?1049l"
    output.should contain "\e[?25h"
  end

  it "starts and stops once" do
    output = written do |io|
      session = TUIUtil::Session.new(io, input: false, alt_screen: true)
      2.times { session.start }
      2.times { session.stop }
    end
    output.scan("\e[?1049h").size.should eq 1
    output.scan("\e[?1049l").size.should eq 1
  end

  it "asks for no reports without a terminal to read them from" do
    output = written do |io|
      TUIUtil::Session.open(io, input: false, mouse: true, focus: true) { }
    end
    output.should_not contain TUIUtil::Session::FOCUS_ON
    output.should_not contain TUIUtil::Program::MOUSE_ON
  end
end

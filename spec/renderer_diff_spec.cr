require "./spec_helper"
require "vtutil"
require "xpty"

# A renderer on a pseudo terminal of a fixed size, and the emulated screen its output ends up on.
private class Screen
  getter pty : Xpty::UnixPty
  getter renderer : TUIUtil::Renderer
  getter terminal : VTUtil::Terminal

  def initialize(@cols : Int32, @rows : Int32, alt_screen : Bool = false)
    @pty = Xpty::UnixPty.new(@cols, @rows)
    @renderer = TUIUtil::Renderer.new(@pty.slave, alt_screen: alt_screen)
    @terminal = VTUtil::Terminal.new(@cols, @rows)
    @emulator = VTUtil::Emulator.new(@terminal)
  end

  # Runs the block and returns what it wrote, after showing it on the screen.
  def output(& : TUIUtil::Renderer ->) : String
    yield @renderer
    # A device status request nobody answers marks the end of the output.
    @pty.slave << "\e[5n"
    @pty.slave.flush
    written = IO::Memory.new
    buffer = Bytes.new(4096)
    until written.to_s.ends_with?("\e[5n")
      count = @pty.master.read(buffer)
      break if count == 0
      written.write(buffer[0, count])
    end
    text = written.to_s.rchop("\e[5n")
    @emulator.feed(text)
    text
  end

  def draw(view : String) : String
    output(&.render(view))
  end

  # What the screen shows, styles and the cursor's row included. Its column depends on the line written last.
  def picture : String
    String.build { |io| @terminal.replay(io) }.gsub(/\e\[(\d+);\d+H/, "\e[\\1H")
  end

  def close : Nil
    @pty.close
  end
end

private def screen(cols = 20, rows = 6, alt_screen = false, & : Screen ->) : Nil
  screen = Screen.new(cols, rows, alt_screen)
  begin
    yield screen
  ensure
    screen.close
  end
end

describe "TUIUtil::Renderer.closed?" do
  it "is true for lines that end in no style and no link" do
    TUIUtil::Renderer.closed?("plain 日本").should be_true
    TUIUtil::Renderer.closed?("\e[1mbold\e[m").should be_true
    TUIUtil::Renderer.closed?("\e[1mbold\e[0m").should be_true
    TUIUtil::Renderer.closed?("\e]8;;http://a.b\e\\link\e]8;;\e\\").should be_true
    TUIUtil::Renderer.closed?("\e]8;;http://a.b\alink\e]8;;\a").should be_true
  end

  it "is false for lines that act on the ones below" do
    TUIUtil::Renderer.closed?("\e[1mbold").should be_false
    TUIUtil::Renderer.closed?("\e[1mbold\e[39m").should be_false
    TUIUtil::Renderer.closed?("\e]8;;http://a.b\e\\link").should be_false
    TUIUtil::Renderer.closed?("\e[2Aup").should be_false
    TUIUtil::Renderer.closed?("a\tb").should be_false
  end
end

describe "TUIUtil::Renderer line updates" do
  it "writes only the lines that changed" do
    screen do |s|
      s.draw("one\ntwo\nthree")
      s.draw("one\n2\nthree").should eq "\e[?2026h\e[1A\r\e[2K2\e[1B\e[?2026l"
      s.terminal.row_text(0).rstrip.should eq "one"
      s.terminal.row_text(1).rstrip.should eq "2"
      s.terminal.row_text(2).rstrip.should eq "three"
    end
  end

  it "writes nothing when only padding changed" do
    screen do |s|
      s.draw("one\ntwo")
      s.draw("one  \ntwo").should eq ""
    end
  end

  it "draws every line when a style runs on over a line end" do
    screen do |s|
      s.draw("\e[31mone\ntwo\e[m")
      s.draw("\e[32mone\ntwo\e[m").should contain "two"
    end
  end

  it "keeps a style left open out of the next frame" do
    screen do |s|
      s.draw("one\n\e[1mtwo")
      s.draw("one\ntwo")
      s.picture.should_not contain "1m"
    end
  end

  it "draws every line after #invalidate" do
    screen do |s|
      s.draw("one\ntwo")
      s.renderer.invalidate
      s.draw("one\ntwo").should contain "one"
    end
  end

  it "draws an unchanged view again after a stop on the alternate screen" do
    screen(alt_screen: true) do |s|
      s.output(&.start)
      s.draw("one\ntwo")
      s.output(&.stop(""))
      s.output(&.start)
      s.draw("one\ntwo").should contain "one"
    end
  end

  {false, true}.each do |alt_screen|
    it "shows what a full repaint shows#{" on the alternate screen" if alt_screen}" do
      random = Random.new(7)
      pieces = ["", "a", "plain", "\e[31mred\e[m", "\e[44m  \e[0m", "日本語", "x" * 30, "\e[1mopen", "shut\e[m", "pad   "]
      screen(alt_screen: alt_screen) do |diffed|
        screen(alt_screen: alt_screen) do |full|
          {diffed, full}.each(&.output(&.start))
          lines = Array.new(4) { pieces.sample(random) }
          150.times do
            # Mostly one changed line, sometimes another height, at times taller than the screen.
            lines = Array.new(random.rand(1..8)) { pieces.sample(random) } if random.rand(10) == 0
            lines[random.rand(lines.size)] = pieces.sample(random)
            view = lines.join('\n')
            diffed.draw(view)
            full.renderer.invalidate
            full.draw(view)
            diffed.picture.should eq full.picture
          end
        end
      end
    end
  end
end

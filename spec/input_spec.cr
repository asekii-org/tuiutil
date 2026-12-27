require "./spec_helper"

describe "TUIUtil::Program.uncook" do
  it "turns newlines typed before raw mode back into carriage returns" do
    buf = "ab\ncd\n".to_slice.dup
    TUIUtil::Program.uncook(buf, buf.size, 3).should eq 0
    String.new(buf).should eq "ab\rcd\n"
  end

  it "carries the cooked count across reads" do
    buf = "a\nb".to_slice.dup
    TUIUtil::Program.uncook(buf, buf.size, 5).should eq 2
    String.new(buf).should eq "a\rb"
  end

  it "leaves input after raw mode alone" do
    buf = "\n".to_slice.dup
    TUIUtil::Program.uncook(buf, 1, 0).should eq 0
    String.new(buf).should eq "\n"
  end
end

# Quits at start, or never.
private class IdleModel < TUIUtil::Model
  def initialize(@quits : Bool)
  end

  def init : TUIUtil::Cmd?
    @quits ? TUIUtil::QUIT : nil
  end

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    nil
  end

  def view : String
    ""
  end
end

private def run_idle(quits : Bool = false, **options) : Nil
  File.open(File::NULL, "w") do |output|
    TUIUtil::Program.new(IdleModel.new(quits), **options, output: output).run
  end
end

# Runs only in a process without a controlling terminal, as in CI or under `setsid`.
describe "TUIUtil::Program#run without a terminal" do
  before_each do
    if tty = TUIUtil::Term.open_tty
      tty.close
      pending!("the process has a terminal")
    end
  end

  it "raises when only a key could end the program" do
    expect_raises(TUIUtil::Error, "no terminal to read keys from") { run_idle }
  end

  it "runs until the timeout" do
    expect_raises(TUIUtil::TimedOut) { run_idle(timeout: 10.milliseconds) }
  end

  it "runs a program that ends by itself" do
    run_idle(quits: true, self_ending: true)
  end

  it "runs a program that reads no keys" do
    run_idle(quits: true, input: false)
  end
end

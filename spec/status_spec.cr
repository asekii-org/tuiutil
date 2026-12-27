require "./spec_helper"

private def written(& : TUIUtil::Status ->) : String
  output = IO::Memory.new
  yield TUIUtil::Status.new(output)
  output.to_s
end

private TITLE_A = "\e]2;a\e\\"
private SAVE    = TUIUtil::Status::SAVE_TITLE
private RESTORE = TUIUtil::Status::RESTORE_TITLE
private CLEAR   = TUIUtil::Status::CLEAR_PROGRESS

describe TUIUtil::Status do
  it "saves the title once and restores it" do
    written do |status|
      status.title = "a"
      status.title = "b"
      status.title = nil
      status.title = nil
    end.should eq "#{SAVE}#{TITLE_A}\e]2;b\e\\#{RESTORE}"
  end

  it "shows and clears progress" do
    written do |status|
      status.progress(140, :error)
      status.progress(nil, :normal)
    end.should eq "\e]9;4;2;100\e\\#{CLEAR}"
  end

  it "takes back only what it set" do
    written(&.stop).should be_empty
    written do |status|
      status.title = "a"
      status.hide
      status.show
      status.stop
      status.stop
    end.should eq "#{SAVE}#{TITLE_A}#{RESTORE}#{SAVE}#{TITLE_A}#{RESTORE}"
  end

  it "notifies" do
    written(&.notify("done", nil)).should eq "\e]9;done\e\\"
    written(&.notify("a;b", "x;y")).should eq "\e]777;notify;x,y;a;b\e\\"
  end

  it "keeps text from ending or changing the sequence" do
    written(&.notify("a\e\\b\u{9c}\a", nil)).should eq "\e]9;a \\b  \e\\"
    written(&.notify("4;1;50", nil)).should eq "\e]9; 4;1;50\e\\"
  end

  it "writes nothing when disabled" do
    output = IO::Memory.new
    status = TUIUtil::Status.new(output, false)
    status.title = "a"
    status.stop
    output.to_s.should be_empty
  end
end

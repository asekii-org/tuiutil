require "./spec_helper"
require "vtutil/vt"
require "file_utils"

private alias Clipboard = TUIUtil::Clipboard
# Stand-ins for `wl-copy` and `wl-paste`, which keep one type in files. No spec may touch the clipboard of the desktop it
# runs on.
private FAKES = {
  "wl-copy" => <<-'SH',
    #!/bin/sh
    dir=${0%/*}; type=text/plain
    while [ $# -gt 0 ]; do
      case $1 in
        --type) type=$2; shift ;;
        --primary) dir=$dir/primary ;;
      esac
      shift
    done
    /bin/mkdir -p "$dir"; printf %s "$type" > "$dir/type"; exec /bin/cat > "$dir/data"
    SH
  "wl-paste" => <<-'SH',
    #!/bin/sh
    dir=${0%/*}; list=; want=
    while [ $# -gt 0 ]; do
      case $1 in
        --type) want=$2; shift ;;
        --list-types) list=1 ;;
        --primary) dir=$dir/primary ;;
      esac
      shift
    done
    [ -f "$dir/type" ] || { echo "Nothing is copied" >&2; exit 1; }
    read -r type < "$dir/type"
    if [ "$list" ]; then
      echo "$type"
      [ "$type" = text/plain ] && echo UTF8_STRING
      exit 0
    fi
    [ -z "$want" ] || [ "$want" = "$type" ] || [ "$want" = UTF8_STRING ] || exit 1
    exec /bin/cat "$dir/data"
    SH
}

# Runs the block with only *programs* on the path.
private def with_programs(programs : Hash(String, String), &) : Nil
  dir = File.tempname("tuiutil-spec")
  Dir.mkdir(dir)
  path = ENV["PATH"]?
  begin
    programs.each { |name, script| File.write(File.join(dir, name), script, perm: 0o755) }
    ENV["PATH"] = dir
    yield
  ensure
    ENV["PATH"] = path
    FileUtils.rm_rf(dir)
  end
end

private alias Event = VTUtil::Terminal::Event

private TEXT = "text/plain"
private PNG  = "image/png"

private def b64(text : String | Bytes) : String
  Base64.strict_encode(text)
end

# A client without a terminal: a spec reads what it writes and types the answers.
private class Line
  getter client : Clipboard::Client
  getter queries : TUIUtil::Queries

  def initialize(pastes = [] of String)
    @output = IO::Memory.new
    @queries = TUIUtil::Queries.new(@output)
    @client = Clipboard::Client.new(@output, @queries, pastes: pastes, name: "spec")
    @parser = TUIUtil::InputParser.new
    @parser.expect_replies = true
    @client.announce
  end

  # Returns what was written since the last call.
  def written : String
    @output.to_s.tap { @output.clear }
  end

  # Returns the packets written since the last call, as keys and payload.
  def packets : Array({String, String})
    written.scan(/\e\]5522;([^;\e]*);?([^\e]*)\e\\/).map { |match| {match[1], match[2]} }
  end

  def run(cmd : TUIUtil::Cmd) : Nil
    cmd.call.as(Clipboard::Request).perform(@client)
  end

  # Takes in what a terminal sends and returns what the model should hear.
  def feed(bytes : String | Bytes) : Array(TUIUtil::Msg)
    msgs = @parser.feed(bytes.to_slice, false).compact_map do |msg|
      case msg
      when TUIUtil::Queries::Reply then @queries.receive(msg)
      when Clipboard::Report
        @client.receive(msg.body)
        nil
      else msg
      end
    end
    msgs + heard
  end

  def heard : Array(TUIUtil::Msg)
    msgs = [] of TUIUtil::Msg
    while msg = @client.take
      msg = msg.cmd.call if msg.is_a?(Clipboard::DesktopMsg)
      msgs << msg if msg
    end
    msgs
  end

  # Answers whether the terminal speaks the protocol.
  def speaks(yes = true) : Array(TUIUtil::Msg)
    feed("\e[?5522;#{yes ? 2 : 0}$y\e[?62c")
  end

  # Returns the id of the request in *keys*.
  def id(keys : String) : String
    keys.match!(/:id=([^:]+)/)[1]
  end

  # Sends the packets of a paste event.
  def offer(types : String, primary = false) : Array(TUIUtil::Msg)
    pw = ":pw=#{b64("once")}"
    feed("\e]5522;type=read:status=OK#{primary ? ":loc=primary" : ""}#{pw}\e\\" \
         "\e]5522;type=read:status=DATA:mime=#{b64(".")}#{pw};#{b64(types)}\e\\" \
         "\e]5522;type=read:status=DONE#{pw}\e\\")
  end
end

# Joins a `Line` to an emulated terminal, whose clipboard holds *data*.
private class Desk
  getter line : Line
  getter emulator : VTUtil::Emulator
  getter copied = [] of Event::Clipboard

  def initialize(data = {} of String => Bytes, pastes = [] of String, allow = true)
    @line = Line.new(pastes)
    terminal = VTUtil::Terminal.new(40, 10)
    @emulator = VTUtil::Emulator.new(terminal, VTUtil::Emulator::Options.new(read_clipboard: allow))
    terminal.on_event do |event|
      case event
      when Event::ClipboardRead  then event.reply.call(data[event.mime]?)
      when Event::ClipboardTypes then event.reply.call(data.keys)
      when Event::Clipboard      then @copied << event
      end
    end
  end

  # Passes bytes between the two until both are silent.
  def talk : Array(TUIUtil::Msg)
    msgs = @line.heard
    loop do
      written = @line.written
      @emulator.feed(written) unless written.empty?
      answer = @emulator.take_output
      return msgs if answer.empty?
      msgs.concat(@line.feed(answer))
    end
  end

  def run(cmd : TUIUtil::Cmd) : Array(TUIUtil::Msg)
    @line.run(cmd)
    talk
  end
end

describe TUIUtil::Clipboard do
  it "reads back the text it writes for a terminal" do
    sequence = TUIUtil::Clipboard.osc52("héllo")
    sequence.should start_with "\e]52;c;"
    TUIUtil::Clipboard.parse(sequence.lchop("\e]").rchop('\a')).should eq "héllo"
  end

  it "finds no text in a request, another reply or broken data" do
    TUIUtil::Clipboard.parse("52;c;?").should be_nil
    TUIUtil::Clipboard.parse("11;rgb:00/00/00").should be_nil
    TUIUtil::Clipboard.parse("52;c;*").should be_nil
  end
end

describe Clipboard::Client do
  describe "in an emulated terminal" do
    it "reads several types at once, and leaves out what is missing" do
      image = Random.new(1).random_bytes(10_000)
      desk = Desk.new({TEXT => "hi".to_slice, PNG => image})
      msg = desk.run(Clipboard.read_cmd(TEXT, PNG, "text/html")).first.as(TUIUtil::ClipboardDataMsg)
      msg.error.should be_nil
      msg.pasted?.should be_false
      msg.text.should eq "hi"
      msg[PNG]?.should eq image
      msg["text/html"]?.should be_nil
      desk.line.client.pending?.should be_false
    end

    it "lists the types" do
      desk = Desk.new({TEXT => "hi".to_slice, PNG => Bytes[1]})
      msg = desk.run(Clipboard.types_cmd).first.as(TUIUtil::ClipboardTypesMsg)
      msg.mimes.should eq [TEXT, PNG]
      msg.offers?(PNG).should be_true
      msg.offers?("text/html").should be_false
    end

    it "writes all types, empty and long ones too" do
      desk = Desk.new
      image = Random.new(2).random_bytes(10_000)
      msg = desk.run(Clipboard.write_cmd({TEXT => "hi".to_slice, PNG => image, "x/none" => Bytes.empty}, primary: true))
      msg.first.as(TUIUtil::ClipboardWrittenMsg).error.should be_nil
      msg.first.as(TUIUtil::ClipboardWrittenMsg).mimes.should eq [TEXT, PNG, "x/none"]
      desk.copied.size.should eq 1
      desk.copied.first.target.primary?.should be_true
      desk.copied.first.data.should eq({TEXT => "hi".to_slice, PNG => image, "x/none" => Bytes.empty})
    end

    it "tells of a refusal" do
      desk = Desk.new({TEXT => "hi".to_slice}, allow: false)
      msg = desk.run(Clipboard.read_cmd(TEXT)).first.as(TUIUtil::ClipboardDataMsg)
      msg.error.should eq "EPERM"
      msg.data.should be_empty
      desk.run(Clipboard.types_cmd).first.as(TUIUtil::ClipboardTypesMsg).error.should eq "EPERM"
    end

    it "gives text for a plain request" do
      desk = Desk.new({TEXT => "hi".to_slice})
      desk.line.client.ask
      desk.talk.map(&.as(TUIUtil::ClipboardMsg).text).should eq ["hi"]
    end

    it "turns a paste event for text into a paste" do
      desk = Desk.new(pastes: [PNG], allow: false)
      desk.talk
      desk.emulator.paste("héllo\nthere")
      desk.talk.map(&.as(TUIUtil::PasteMsg).text).should eq ["héllo\nthere"]
      desk.line.client.withdraw
      desk.talk
      desk.emulator.paste("x")
      String.new(desk.emulator.take_output).should eq "x"
    end
  end

  it "asks once whether the terminal speaks the protocol, unheard by the model" do
    line = Line.new
    line.written.should be_empty
    line.run(Clipboard.types_cmd)
    line.run(Clipboard.read_cmd(TEXT))
    line.written.should eq "\e[?5522$p\e[c"
    line.client.pending?.should be_true
    line.speaks.should be_empty
    line.packets.size.should eq 2
    line.run(Clipboard.types_cmd)
    line.packets.size.should eq 1
  end

  it "keeps a model's own question about the mode apart" do
    line = Line.new
    line.run(Clipboard.types_cmd)
    line.queries.ask_mode(5522)
    line.speaks.should be_empty
    line.speaks.map(&.as(TUIUtil::ModeMsg).mode).should eq [5522]
  end

  it "fails at once with neither the protocol nor a clipboard program" do
    line = Line.new
    line.run(Clipboard.read_cmd(TEXT))
    line.run(Clipboard.types_cmd)
    line.run(Clipboard.write_cmd({TEXT => "x"}))
    msgs = [] of TUIUtil::Msg
    with_programs({} of String => String) { msgs = line.speaks(false) }
    data, types, written = msgs
    data.as(TUIUtil::ClipboardDataMsg).error.should eq "ENOSYS"
    types.as(TUIUtil::ClipboardTypesMsg).error.should eq "ENOSYS"
    written.as(TUIUtil::ClipboardWrittenMsg).error.should eq "ENOSYS"
    line.client.pending?.should be_false
  end

  describe "with a clipboard program in place of the protocol" do
    it "writes the first type and reads what there is" do
      with_programs(FAKES) do
        line = Line.new
        image = Random.new(4).random_bytes(10_000)
        line.run(Clipboard.write_cmd({PNG => image, TEXT => "x".to_slice}))
        written = line.speaks(false).first.as(TUIUtil::ClipboardWrittenMsg)
        written.error.should be_nil
        written.mimes.should eq [PNG]

        line.run(Clipboard.types_cmd)
        line.run(Clipboard.read_cmd(PNG, TEXT))
        types, data = line.heard
        types.as(TUIUtil::ClipboardTypesMsg).mimes.should eq [PNG]
        data.as(TUIUtil::ClipboardDataMsg).data.should eq({PNG => image})
      end
    end

    it "finds text under another name, and keeps the primary selection apart" do
      with_programs(FAKES) do
        line = Line.new
        line.run(Clipboard.write_cmd({TEXT => "héllo"}, primary: true))
        line.speaks(false)
        line.run(Clipboard.read_cmd(TEXT, primary: true))
        line.run(Clipboard.read_cmd(TEXT))
        primary, other = line.heard.map(&.as(TUIUtil::ClipboardDataMsg))
        primary.text.should eq "héllo"
        # An empty clipboard is no failure.
        other.data.should be_empty
        other.error.should be_nil
      end
    end

    it "takes text from programs that know nothing else" do
      with_programs({"pbpaste" => "#!/bin/sh\nprintf hi\n", "pbcopy" => "#!/bin/sh\nexec /bin/cat >/dev/null\n"}) do
        line = Line.new
        line.run(Clipboard.types_cmd)
        line.run(Clipboard.read_cmd(PNG, TEXT))
        line.run(Clipboard.write_cmd({PNG => "png", TEXT => "x"}))
        line.run(Clipboard.write_cmd({PNG => "png"}))
        types, data, written, failed = line.speaks(false)
        types.as(TUIUtil::ClipboardTypesMsg).mimes.should eq [TEXT]
        data.as(TUIUtil::ClipboardDataMsg).data.should eq({TEXT => "hi".to_slice})
        written.as(TUIUtil::ClipboardWrittenMsg).mimes.should eq [TEXT]
        failed.as(TUIUtil::ClipboardWrittenMsg).error.should eq "ENOSYS"
      end
    end

    it "reads and writes plain text" do
      with_programs(FAKES) do
        Clipboard.write("a\nb\n").should be_true
        Clipboard.read.should eq "a\nb\n"
      end
      with_programs({} of String => String) do
        Clipboard.write("x").should be_false
        Clipboard.read.should be_nil
      end
    end
  end

  it "falls back to OSC 52 for text, and takes one answer" do
    line = Line.new
    line.feed("\e]52;c;aGk=\a").should be_empty
    line.client.ask
    line.speaks(false).should be_empty
    line.written.should end_with Clipboard::ASK
    line.feed("\e]52;c;aGk=\a").map(&.as(TUIUtil::ClipboardMsg).text).should eq ["hi"]
    line.feed("\e]52;c;aGk=\a").should be_empty
  end

  it "refuses types that would break the list" do
    line = Line.new
    line.run(Clipboard.read_cmd("text/plain image/png"))
    line.run(Clipboard.read_cmd([] of String))
    line.run(Clipboard.write_cmd({"" => "x"}))
    first, second, third = line.heard
    first.as(TUIUtil::ClipboardDataMsg).error.should eq "EINVAL"
    second.as(TUIUtil::ClipboardDataMsg).error.should eq "EINVAL"
    third.as(TUIUtil::ClipboardWrittenMsg).error.should eq "EINVAL"
    line.written.should be_empty
  end

  # kitty joins the packets of a type before it decodes them, and refuses padding in between.
  it "pads only the last packet of a type" do
    line = Line.new
    data = Random.new(3).random_bytes(10_000)
    line.run(Clipboard.write_cmd({PNG => data, "x/none" => Bytes.empty}))
    line.speaks
    packets = line.packets
    packets.first[0].should start_with "type=write:id="
    packets.last.should eq({"type=wdata", ""})
    chunks = packets.select { |keys, _| keys == "type=wdata:mime=#{b64(PNG)}" }.map(&.[1])
    chunks.size.should eq 4
    chunks[..-2].any?(&.includes?('=')).should be_false
    chunks.all? { |chunk| Base64.decode(chunk).size <= 4096 }.should be_true
    Base64.decode(chunks.join).should eq data
    packets.should contain({"type=wdata:mime=#{b64("x/none")}", ""})
  end

  it "names itself with one password, so that it can be allowed for good" do
    line = Line.new
    line.run(Clipboard.read_cmd(TEXT, primary: true))
    line.run(Clipboard.read_cmd(TEXT))
    line.speaks
    first, second = line.packets.map(&.[0])
    first.should contain ":loc=primary:name=#{b64("spec")}:pw="
    first[/:pw=.*/].should eq second[/:pw=.*/]
    line.id(first).should_not eq line.id(second)
  end

  it "reads an answer split at any byte, each packet padded by itself" do
    (1..60).each do |at|
      line = Line.new
      line.run(Clipboard.read_cmd(TEXT))
      line.speaks
      id = line.id(line.packets.first[0])
      mime = "mime=#{b64(TEXT)}"
      bytes = "\e]5522;type=read:status=OK:id=#{id}\e\\" \
              "\e]5522;type=read:status=DATA:id=#{id}:#{mime};#{b64("h")}\e\\" \
              "\e]5522;type=read:status=DATA:id=#{id}:#{mime};#{b64("i")}\e\\" \
              "\e]5522;type=read:status=DONE:id=#{id}\e\\".to_slice
      msgs = line.feed(bytes[0, at]) + line.feed(bytes[at..])
      msgs.map(&.as(TUIUtil::ClipboardDataMsg).text).should eq ["hi"]
    end
  end

  it "ends a request on broken data and drops answers to others" do
    line = Line.new
    line.run(Clipboard.read_cmd(TEXT))
    line.speaks
    id = line.id(line.packets.first[0])
    line.feed("\e]5522;type=read:status=DONE:id=other\e\\").should be_empty
    msgs = line.feed("\e]5522;type=read:status=DATA:id=#{id}:mime=#{b64(TEXT)};!!!!\e\\")
    msgs.map(&.as(TUIUtil::ClipboardDataMsg).error).should eq ["EINVAL"]
    line.feed("\e]5522;type=read:status=DONE:id=#{id}\e\\").should be_empty
  end

  it "gives up what the terminal does not answer" do
    line = Line.new
    line.run(Clipboard.read_cmd(TEXT))
    line.speaks
    line.client.give_up
    line.heard.map(&.as(TUIUtil::ClipboardDataMsg).error).should eq ["ETIMEDOUT"]
    line.client.pending?.should be_false
  end

  describe "paste events" do
    it "read the first wanted type, with the one-time password and a name" do
      line = Line.new([PNG, "image/jpeg"])
      line.written.should eq "\e[?5522h"
      line.offer("image/jpeg text/plain image/png\n", primary: true).should be_empty
      packets = line.packets
      packets.size.should eq 1
      keys, payload = packets.first
      keys.should end_with ":loc=primary:name=#{b64("Paste event")}:pw=#{b64("once")}"
      payload.should eq b64(PNG)
      id = line.id(keys)
      msg = line.feed("\e]5522;type=read:status=DATA:id=#{id}:mime=#{b64(PNG)};#{b64("png")}\e\\" \
                      "\e]5522;type=read:status=DONE:id=#{id}\e\\").first.as(TUIUtil::ClipboardDataMsg)
      msg.pasted?.should be_true
      msg[PNG]?.should eq "png".to_slice
    end

    it "fall back to text, under any of its names" do
      {"text/plain", "text/plain;charset=utf-8", "text/html\nUTF8_STRING\n"}.each do |types|
        line = Line.new([PNG])
        line.offer(types)
        line.packets.map(&.[1]).should eq [b64(TEXT)]
      end
    end

    it "prefer text where the program lists it first" do
      line = Line.new([TEXT, PNG])
      line.offer("image/png UTF8_STRING")
      line.packets.map(&.[1]).should eq [b64(TEXT)]
    end

    it "bring nothing without a type the program can use" do
      line = Line.new([PNG])
      line.written
      line.offer("text/html").should be_empty
      line.written.should be_empty
    end

    it "are ignored unless asked for" do
      line = Line.new
      line.offer(TEXT).should be_empty
      line.written.should be_empty
    end
  end
end

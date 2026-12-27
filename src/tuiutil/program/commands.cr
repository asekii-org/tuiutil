module TUIUtil
  # A deferred computation the program runs in its own fiber; its message, if any, goes to `Model#update`.
  alias Cmd = Proc(Msg?)

  # Ends the program normally.
  QUIT = -> { QuitMsg.new.as(Msg?) }

  # Ends the program as aborted; `Program#run` raises `TUIUtil::Aborted`.
  INTERRUPT = -> { InterruptMsg.new.as(Msg?) }

  # Suspends the program as ctrl+z does in cooked mode, with the terminal restored until it continues. Raw mode sends
  # ctrl+z as a key, so the model returns this for it.
  SUSPEND = -> { SuspendMsg.new.as(Msg?) }

  # Returns a command that prints *text* above the inline frame, into the terminal's history.
  def self.print_above(text : String) : Cmd
    -> { PrintMsg.new(text).as(Msg?) }
  end

  # Returns a command that moves the program to the alternate screen, or back inline when *on* is false. The model
  # gets a `ResizeMsg` afterwards.
  def self.alt_screen(on : Bool) : Cmd
    -> { ScreenMsg.new(on).as(Msg?) }
  end

  # Returns a command that runs every one of *cmds*.
  def self.batch(cmds : Enumerable(Cmd?)) : Cmd?
    list = [] of Cmd
    cmds.each { |cmd| list << cmd if cmd }
    return nil if list.empty?
    return list.first if list.size == 1
    -> { BatchMsg.new(list).as(Msg?) }
  end

  # :ditto:
  def self.batch(*cmds : Cmd?) : Cmd?
    batch(cmds.to_a)
  end

  # Returns a command that sends the message *block* builds after *span*.
  def self.tick(span : Time::Span, &block : -> Msg?) : Cmd
    -> {
      sleep span
      block.call
    }
  end

  # :nodoc:
  class BatchMsg < Msg
    getter cmds : Array(Cmd)

    def initialize(@cmds : Array(Cmd))
    end
  end
end

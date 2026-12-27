module TUIUtil
  # How the terminal shows the progress of a program.
  enum ProgressState
    # Work goes on.
    Normal = 1
    # Work failed.
    Error = 2
    # Work goes on for an unknown time; the percentage is ignored.
    Busy = 3
    # Work waits, for example for an answer.
    Paused = 4
  end

  # Returns a command that sets the title of the terminal window, or restores the earlier one when *text* is nil. The
  # program restores it too when it ends or hands over the terminal.
  def self.window_title(text : String?) : Cmd
    status_cmd { |status| status.title = text }
  end

  # Returns a command that shows *percent* (0 to 100) in the terminal's tab or taskbar entry, or nothing when it is nil.
  # The program removes it when it ends. Terminals without support ignore it.
  def self.progress(percent : Int32?, state : ProgressState = ProgressState::Normal) : Cmd
    status_cmd { |status| status.progress(percent, state) }
  end

  # Returns a command that shows *text* as a desktop notification, under *title* if given. Terminals without support
  # ignore it, and fewer support a title.
  def self.notify(text : String, title : String? = nil) : Cmd
    status_cmd { |status| status.notify(text, title) }
  end

  private def self.status_cmd(&action : Status -> _) : Cmd
    -> { Status::Request.new(action).as(Msg?) }
  end

  # Writes what a terminal shows outside its screen, and takes back what would outlast the program.
  #
  # `Program` keeps one; models use `TUIUtil.window_title`, `TUIUtil.progress` and `TUIUtil.notify`.
  class Status
    # Asks the program to change its status.
    class Request < Msg
      include HostRequest

      # :nodoc:
      def initialize(@action : Status -> Nil)
      end

      # Makes the change on *status*.
      def perform(status : Status) : Nil
        @action.call(status)
      end
    end

    SAVE_TITLE     = "\e[22;2t"
    RESTORE_TITLE  = "\e[23;2t"
    CLEAR_PROGRESS = "\e]9;4;0\e\\"

    # The sequences that show the current title and progress.
    @title : String?
    @progress : String?

    # Writes to *output*, or nowhere unless *enabled*.
    def initialize(@output : IO, @enabled : Bool = true)
    end

    # Sets the window title, or restores the earlier one for nil.
    def title=(text : String?) : Nil
      saved = @title
      @title = text.try { |t| "\e]2;#{plain(t)}\e\\" }
      if title = @title
        write(saved ? title : SAVE_TITLE + title)
      elsif saved
        write(RESTORE_TITLE)
      end
    end

    # Shows *percent*, or no progress for nil.
    def progress(percent : Int32?, state : ProgressState) : Nil
      @progress = percent.try { |p| "\e]9;4;#{state.value};#{p.clamp(0, 100)}\e\\" }
      write(@progress || CLEAR_PROGRESS)
    end

    # Shows *text* as a desktop notification.
    def notify(text : String, title : String?) : Nil
      text = plain(text)
      if title
        write("\e]777;notify;#{plain(title).tr(";", ",")};#{text}\e\\")
      else
        # A number in front would make it another command, such as progress.
        text = " #{text}" if text.matches?(/\A\d+(;|\z)/)
        write("\e]9;#{text}\e\\")
      end
    end

    # Gives the terminal back as it was; `#show` brings the status back.
    def hide : Nil
      write(RESTORE_TITLE) if @title
      write(CLEAR_PROGRESS) if @progress
    end

    # Brings back the status `#hide` took away.
    def show : Nil
      @title.try { |title| write(SAVE_TITLE + title) }
      @progress.try { |progress| write(progress) }
    end

    # Gives the terminal back for good.
    def stop : Nil
      hide
      @title = @progress = nil
    end

    # A control character would end the sequence early.
    private def plain(text : String) : String
      text.gsub { |char| char.control? ? ' ' : char }
    end

    private def write(sequence : String) : Nil
      return unless @enabled
      @output << sequence
      @output.flush
    end
  end
end

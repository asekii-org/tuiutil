module TUIUtil
  # Returns a command that shows *notification*, in place of an earlier one with the same id.
  #
  # ```
  # note = TUIUtil::Notification.new("Tests failed", id: "tests", buttons: ["Retry"])
  # TUIUtil.notify(note)
  # ```
  def self.notify(notification : Notification) : Cmd
    Notifications.request(&.show(notification))
  end

  # Returns a command that closes the notification with the id *id*, if it still shows.
  def self.close_notification(id : String) : Cmd
    Notifications.request(&.close(id))
  end

  # Desktop notifications through the terminal; see `Notification` and `TUIUtil.notify`.
  module Notifications
    # Returns the sequence that shows *text* under *title* in terminals without kitty's protocol.
    # :nodoc:
    def self.basic(text : String, title : String?) : String
      text = plain(text)
      return "\e]777;notify;#{plain(title).tr(";", ",")};#{text}\e\\" if title
      # A number in front would make it another command, such as progress.
      text = " #{text}" if text.matches?(/\A\d+(;|\z)/)
      "\e]9;#{text}\e\\"
    end

    # :nodoc:
    def self.request(&action : Client ->) : Cmd
      Cmd.new { Request.new(action).as(Msg?) }
    end

    # A control character would end the sequence early.
    private def self.plain(text : String) : String
      text.gsub { |char| char.control? ? ' ' : char }
    end
  end
end

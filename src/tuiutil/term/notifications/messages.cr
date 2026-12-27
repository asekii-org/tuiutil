module TUIUtil
  # A desktop notification with buttons, an icon and other extras, shown with `TUIUtil.notify`.
  #
  # Terminals that speak kitty's notification protocol show all of it, others only title and text.
  #
  # ```
  # note = TUIUtil::Notification.new("3 errors", title: "Build failed", id: "build", icon: "error", buttons: ["Retry"])
  # ```
  class Notification
    # How much a notification wants to be seen.
    enum Urgency
      Low
      Normal
      # Stays until the user closes it, on most desktops.
      Critical
    end

    # When a notification shows.
    enum Occasion
      Always
      # Only while the terminal's window does not have the focus.
      Unfocused
      # Only while the program cannot be seen, as in a hidden tab.
      Invisible
    end

    getter text : String
    getter title : String?
    # The name by which a later notification replaces this one and `TUIUtil.close_notification` closes it.
    getter id : String?
    getter buttons : Array(String)
    getter urgency : Urgency
    getter occasion : Occasion
    # The name of an icon: `error`, `warning`, `info`, `question`, `help`, or one of the desktop's icon theme.
    getter icon : String?
    # A picture in place of the icon: the bytes of a PNG, JPEG or GIF file.
    getter image : Bytes?
    # The name of a sound: `silent`, `error`, `warning`, `info`, `question`, or nil for the desktop's choice.
    getter sound : String?
    # How long it shows: nil for the desktop's choice, zero until it is closed.
    getter timeout : Time::Span?
    # The name of the program, as the desktop shows it.
    getter app : String
    # Whether a click brings the terminal to the front.
    getter? focus : Bool
    # Whether clicks and closing send a `NotificationMsg`.
    getter? report : Bool

    # *report* sends a `NotificationMsg` when the user clicks the notification or it closes; buttons imply it. Such a
    # notification closes when the program ends or hands over the terminal, since no one could take its answer.
    def initialize(@text : String, *, @title : String? = nil, @id : String? = nil,
                   @buttons : Array(String) = [] of String, @urgency : Urgency = Urgency::Normal,
                   @occasion : Occasion = Occasion::Always, @icon : String? = nil, @image : Bytes? = nil,
                   @sound : String? = nil, @timeout : Time::Span? = nil,
                   @app : String = File.basename(PROGRAM_NAME), @focus : Bool = true, report : Bool = false)
      @report = report || !@buttons.empty?
    end
  end

  # Tells what became of a `Notification` that reports.
  class NotificationMsg < Msg
    enum Kind
      # The user clicked it or one of its buttons.
      Clicked
      # It is gone, whoever closed it.
      Closed
    end

    getter kind : Kind
    # The id of the notification, nil when it has none.
    getter id : String?
    # The label of the button clicked, nil for the notification itself.
    getter button : String?

    delegate clicked?, closed?, to: @kind

    def initialize(@kind : Kind, @id : String? = nil, @button : String? = nil)
    end
  end

  module Notifications
    # Asks the program to show or close a notification.
    class Request < Msg
      include HostRequest

      # :nodoc:
      def initialize(@action : Client ->)
      end

      # Carries the request out.
      def perform(client : Client) : Nil
        @action.call(client)
      end
    end

    # What the terminal said about notifications, `99;…` without introducer and terminator.
    # :nodoc:
    class Report < Msg
      getter body : String

      def initialize(@body : String)
      end
    end
  end
end

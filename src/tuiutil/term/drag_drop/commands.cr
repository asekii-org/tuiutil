require "uri"

module TUIUtil
  # Drags between the program and other windows, through terminals that speak
  # kitty's drag and drop protocol. Other terminals stay silent.
  #
  # Each command sends a `Request`, which a model that runs other models passes
  # on to the program.
  module DragDrop
    # Returns a command that agrees to a drop of *mimes*, the preferred one
    # first. It refuses when the source does not allow *action*.
    def self.accept_cmd(mimes : Enumerable(String), action : DragAction = DragAction::Copy) : Cmd
      list = mimes.to_a
      request(&.accept(list, action))
    end

    # Returns a command that refuses a drop at the current place.
    def self.reject_cmd : Cmd
      request(&.reject)
    end

    # Returns a command that asks for dropped data, which arrives as a
    # `DropDataMsg`. Data can be read from the drop until `.finish_cmd`.
    def self.read_cmd(mime : String) : Cmd
      request(&.read(mime))
    end

    # Returns a command that ends a drop and tells the source what was done, or
    # that nothing was when *action* is `nil`. Every drop needs one.
    def self.finish_cmd(action : DragAction? = DragAction::Copy) : Cmd
      request(&.finish(action))
    end

    # Returns a command that drags *data*, text or bytes by MIME type, out of
    # the program. Send it in answer to a `DragGestureMsg`; a `DragEndMsg`
    # tells how it went.
    #
    # ```
    # DragDrop.start_cmd({"text/uri-list" => DragDrop.uri_list(paths)})
    # ```
    def self.start_cmd(data : Hash(String, _), actions : DragAction = DragAction::Copy) : Cmd
      bytes = data.transform_values(&.to_slice.as(Bytes))
      request(&.start(bytes, actions))
    end

    # Returns a command that calls off a drag started with `.start_cmd`.
    def self.cancel_cmd : Cmd
      request(&.cancel)
    end

    # Returns absolute *paths* as a `text/uri-list`.
    def self.uri_list(paths : Enumerable(String)) : String
      paths.join { |path| "file://#{URI.encode_path(path)}\r\n" }
    end

    private def self.request(&action : Client -> Msg?) : Cmd
      Cmd.new { Request.new(action).as(Msg?) }
    end

    # Asks the program to talk to the terminal about a drag.
    class Request < Msg
      include HostRequest

      # :nodoc:
      def initialize(@action : Client -> Msg?)
      end

      # Carries the request out and returns the answer, if there is one already.
      def perform(client : Client) : Msg?
        @action.call(client)
      end
    end
  end
end

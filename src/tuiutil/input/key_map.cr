module TUIUtil
  # Keys to press in place of others, for one run of a command.
  #
  # Each entry reads `KEY=KEYS`: pressing KEY presses the space-separated KEYS instead, in order, and an empty
  # KEYS ignores KEY. The keys pressed in place of others are not looked up again, so `j=k` and `k=j` swap them.
  #
  # ```
  # map = TUIUtil::KeyMap.parse(["ctrl+j=down", "ctrl+s=: w enter", "q="])
  # ```
  class KeyMap
    @keys = {} of String => Array(Key)

    # Returns the map *entries* describe.
    #
    # Raises `TUIUtil::Error` when an entry has no `=` or names no key.
    def self.parse(entries : Enumerable(String)) : self
      map = new
      entries.each { |entry| map.add(entry) }
      map
    end

    # Adds the entry `KEY=KEYS`.
    #
    # Raises `TUIUtil::Error` when *entry* has no `=` or names no key.
    def add(entry : String) : self
      at = entry.index('=', 1) || raise Error.new("expected KEY=KEYS but got #{entry.inspect}")
      from = key(entry[0, at], entry)
      @keys[from.to_s] = entry[at + 1..].split.map { |name| key(name, entry) }
      self
    end

    # Returns the keys to press in place of *key*, or nil when it is pressed as it is.
    def []?(key : Key) : Array(Key)?
      @keys[key.to_s]?
    end

    def empty? : Bool
      @keys.empty?
    end

    # Returns *model*, with this map applied to the keys it gets when the map is not empty.
    def wrap(model : Model) : Model
      empty? ? model : Remapped.new(model, self)
    end

    private def key(name : String, entry : String) : Key
      Key.parse(name) || raise Error.new("unknown key #{name.inspect} in #{entry.inspect}")
    end

    # A model that gets its keys through a `KeyMap`.
    # :nodoc:
    class Remapped < Model
      def initialize(@model : Model, @map : KeyMap)
      end

      def init : Cmd?
        @model.init
      end

      def view : String
        @model.view
      end

      def pointer_shape(x : Int32, y : Int32) : VTUtil::PointerShape
        @model.pointer_shape(x, y)
      end

      def text_cursor : TextCursor?
        @model.text_cursor
      end

      def focused=(value : Bool) : Nil
        @model.focused = value
      end

      def update(msg : Msg) : Cmd?
        return @model.update(msg) unless msg.is_a?(KeyMsg | KeyReleaseMsg) && (keys = @map[msg.key]?)
        cmds = [] of Cmd?
        keys.each do |key|
          cmd = @model.update(remap(msg, key))
          return cmd if cmd == QUIT || cmd == INTERRUPT
          cmds << cmd
        end
        TUIUtil.batch(cmds)
      end

      private def remap(msg : KeyMsg | KeyReleaseMsg, key : Key) : Msg
        case msg
        in KeyMsg        then KeyMsg.new(key, repeat: msg.repeat?, release_follows: msg.release_follows?)
        in KeyReleaseMsg then KeyReleaseMsg.new(key)
        end
      end
    end
  end
end

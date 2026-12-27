module TUIUtil
  # Terminal queries and modes on file descriptors.
  module Term
    lib LibTerm
      {% if flag?(:darwin) %}
        TIOCGWINSZ = 0x40087468_u64
        FIONREAD   = 0x4004667f_u64
        O_NOCTTY   =        0x20000
      {% else %}
        TIOCGWINSZ = 0x5413_u64
        FIONREAD   = 0x541b_u64
        O_NOCTTY   =      0o400
      {% end %}

      struct Winsize
        row : UInt16
        col : UInt16
        xpixel : UInt16
        ypixel : UInt16
      end

      fun ioctl(fd : Int32, request : UInt64, ...) : Int32
    end

    # Returns the size of the terminal on *fd* as `{columns, rows}`, or nil when *fd* is no terminal.
    def self.size(fd : Int32) : {Int32, Int32}?
      ws = LibTerm::Winsize.new
      return nil if LibTerm.ioctl(fd, LibTerm::TIOCGWINSZ, pointerof(ws)) != 0
      return nil if ws.col == 0
      {ws.col.to_i32, ws.row.to_i32}
    end

    # :ditto:
    def self.size(io : IO::FileDescriptor) : {Int32, Int32}?
      size(io.fd)
    end

    # Returns how many bytes wait to be read from *io*, or 0 when that can't be told.
    def self.pending(io : IO::FileDescriptor) : Int32
      count = 0
      LibTerm.ioctl(io.fd, LibTerm::FIONREAD, pointerof(count)) == 0 ? count : 0
    end

    # Returns whether *io* is a terminal.
    def self.tty?(io : IO) : Bool
      io.is_a?(IO::FileDescriptor) && io.tty?
    end

    # Returns the controlling terminal opened for reading and writing, or nil when there is none.
    def self.open_tty : File?
      File.open("/dev/tty", "r+")
    rescue File::Error
      nil
    end

    # Returns the controlling terminal opened non-blocking for reading keys, or nil when there is none.
    def self.open_input : IO::FileDescriptor?
      fd = LibC.open("/dev/tty", LibC::O_RDWR | LibTerm::O_NOCTTY | LibC::O_CLOEXEC | LibC::O_NONBLOCK)
      return nil if fd < 0
      IO::FileDescriptor.new(fd)
    end

    # Returns the width of the terminal on *io*, or *fallback* when it is no terminal.
    def self.width(io : IO, fallback : Int32 = 80) : Int32
      return fallback unless io.is_a?(IO::FileDescriptor)
      size(io.fd).try(&.[0]) || fallback
    end
  end
end

module TUIUtil
  # Raised for wrong input, such as a malformed key map, or when a program has no terminal to read keys from.
  class Error < Exception
  end

  # Raised by `Program#run` when the program was interrupted.
  class Aborted < Exception
  end

  # Raised by `Program#run` when the program's timeout elapsed.
  class TimedOut < Exception
  end
end

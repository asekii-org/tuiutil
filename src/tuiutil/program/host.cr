module TUIUtil
  # Runs programs somewhere other than the terminal, such as in a pane of a session.
  module Host
    # Runs *program*'s model until it quits.
    #
    # Raises `TUIUtil::Aborted` when it is interrupted and `TUIUtil::TimedOut` when its timeout elapses.
    abstract def run(program : Program) : Nil
  end
end

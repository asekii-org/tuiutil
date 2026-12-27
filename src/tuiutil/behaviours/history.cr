module TUIUtil
  # Keeps the states to go back to with undo and redo.
  #
  # States are kept as given, so change a copy and never a recorded state.
  class History(T)
    # How many steps are kept.
    getter limit : Int32

    @undo = Deque(T).new
    @redo = [] of T
    # The group of the last change and the state it led to, while the next change can still join it.
    @last : {String, T}? = nil

    def initialize(*, @limit : Int32 = 500)
    end

    # Records the change from *before* to *after*; does nothing when they are equal.
    #
    # Changes of the same *group* that follow each other undo as one step.
    def record(before : T, after : T, *, group : String? = nil) : Nil
      return if before == after
      last = @last
      unless group && last && last[0] == group && last[1] == before
        @undo.push(before)
        @undo.shift if @undo.size > limit
      end
      @redo.clear
      @last = group ? {group, after} : nil
    end

    # Returns the state before the last step, or nil when there is none; *current* is what `#redo` returns to.
    def undo(current : T) : T?
      return nil if @undo.empty?
      @last = nil
      @redo.push(current)
      @undo.pop
    end

    # Returns the state the last `#undo` left, or nil when there is none; *current* is what `#undo` returns to.
    def redo(current : T) : T?
      return nil if @redo.empty?
      @last = nil
      @undo.push(current)
      @redo.pop
    end

    def undo? : Bool
      !@undo.empty?
    end

    def redo? : Bool
      !@redo.empty?
    end

    # Forgets every step.
    def clear : Nil
      @undo.clear
      @redo.clear
      @last = nil
    end
  end
end

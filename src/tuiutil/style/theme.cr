module TUIUtil
  # The colors of an interface, named by role.
  #
  # `.derive` builds a whole theme from a few colors. `copy_with` replaces single roles:
  #
  # ```
  # theme = TUIUtil::Theme.derive(
  #   base: "#1e1e2e", text: "#cdd6f4",
  #   primary: "#cba6f7", secondary: "#f5c2e7", tertiary: "#89b4fa",
  #   error: "#f38ba8", warning: "#f9e2af", info: "#89dceb", success: "#a6e3a1")
  # theme = theme.copy_with(border: theme.border.copy_with(focus: theme.accent.tertiary))
  #
  # TUIUtil::Style.new.border_foreground(theme.border.focus)
  # ```
  record Theme,
    text : Text,
    surface : Surface,
    accent : Accent,
    border : Edge,
    status : Status,
    button : Button,
    diff : Diff,
    syntax : Syntax,
    selection : Color,
    cursor : Color do
    # Text colors, from most to least prominent.
    #
    # *on_primary* is for text on `Accent#primary`.
    record Text, base : Color, subtle : Color, muted : Color, disabled : Color, on_primary : Color

    # Background colors: the window, areas set back from it, panels, and areas that stand out.
    record Surface, base : Color, sunken : Color, panel : Color, raised : Color

    # Brand colors.
    record Accent, primary : Color, secondary : Color, tertiary : Color

    # Colors of borders and dividers: at rest, around the focused element and around a drop target.
    record Edge, base : Color, focus : Color, drop : Color

    # One color in three strengths, from strongest to weakest.
    record Tone, base : Color, subtle : Color, faint : Color do
      # Returns a tone that fades *color* into *background*.
      def self.fade(color : Color, background : Color) : Tone
        new(color, color.blend(background, 0.35), color.blend(background, 0.65))
      end
    end

    # Colors that report a state.
    record Status,
      error : Tone, destructive : Tone, warning : Tone, attention : Tone,
      busy : Tone, info : Tone, success : Tone

    # Button backgrounds.
    record Button, base : Color, subtle : Color, inactive : Color, hovered : Color

    # Colors of one side of a diff: its text, and the backgrounds of code and gutter.
    record Change, text : Color, code : Color, gutter : Color

    # Diff colors.
    record Diff, insert : Change, delete : Change

    # Syntax highlighting colors.
    record Syntax, keyword : Color

    # Returns a theme built from a few colors, given as `Color` or as text for `Color.parse?`.
    #
    # Works for dark and light themes alike. Raises `ArgumentError` for text that is no color.
    def self.derive(*, base : Color | String, text : Color | String,
                    primary : Color | String, secondary : Color | String, tertiary : Color | String,
                    error : Color | String, warning : Color | String,
                    info : Color | String, success : Color | String,
                    destructive : Color | String = error, attention : Color | String = warning,
                    busy : Color | String = secondary, keyword : Color | String = primary) : Theme
      base = color(base)
      text = color(text)
      primary = color(primary)
      secondary = color(secondary)
      tertiary = color(tertiary)
      error = color(error)
      success = color(success)
      destructive = color(destructive)

      new(
        text: Text.new(
          base: text,
          subtle: text.blend(base, 0.2),
          muted: text.blend(base, 0.4),
          disabled: text.blend(base, 0.6),
          on_primary: readable(primary, base, text)),
        surface: Surface.new(
          base: base,
          sunken: base.blend(text, 0.03),
          panel: base.blend(text, 0.07),
          raised: base.blend(text, 0.15)),
        accent: Accent.new(primary, secondary, tertiary),
        border: Edge.new(base: base.blend(text, 0.25), focus: primary, drop: tertiary),
        status: Status.new(
          error: Tone.fade(error, base),
          destructive: Tone.fade(destructive, base),
          warning: Tone.fade(color(warning), base),
          attention: Tone.fade(color(attention), base),
          busy: Tone.fade(color(busy), base),
          info: Tone.fade(color(info), base),
          success: Tone.fade(success, base)),
        button: Button.new(
          base: primary,
          subtle: base.blend(primary, 0.25),
          inactive: base.blend(text, 0.1),
          hovered: primary.blend(text, 0.2)),
        diff: Diff.new(
          insert: Change.new(success, base.blend(success, 0.2), base.blend(success, 0.13)),
          delete: Change.new(destructive, base.blend(destructive, 0.15), base.blend(destructive, 0.08))),
        syntax: Syntax.new(color(keyword)),
        selection: base.blend(primary, 0.3),
        cursor: secondary)
    end

    # Returns `true` if the text is lighter than the background.
    def dark? : Bool
      Theme.luma(surface.base) < Theme.luma(text.base)
    end

    # :nodoc:
    def self.luma(color : Color) : Float64
      r, g, b = color.rgb
      0.299 * r + 0.587 * g + 0.114 * b
    end

    private def self.color(value : Color | String) : Color
      case value
      in Color  then value
      in String then Color.parse?(value) || raise ArgumentError.new("Invalid color: #{value.inspect}")
      end
    end

    private def self.readable(background : Color, a : Color, b : Color) : Color
      # The one that differs more in brightness from the background. Above the method, this comment would break
      # `crystal docs`: the body of a `record` goes through a macro.
      luma = luma(background)
      (luma(a) - luma).abs >= (luma(b) - luma).abs ? a : b
    end
  end
end

require "unicodeutil"
require "vtutil/base"
require "./tuiutil/errors"
require "./tuiutil/ansi/scanner"
require "./tuiutil/ansi/sgr"
require "./tuiutil/ansi/color"
require "./tuiutil/ansi/profile"
require "./tuiutil/ansi/text"
require "./tuiutil/term/term"
require "./tuiutil/key"
require "./tuiutil/program"
require "./tuiutil/key_map"
require "./tuiutil/renderer"
require "./tuiutil/mouse_locator"
require "./tuiutil/click_counter"
require "./tuiutil/click_tracker"

# Headless building blocks for terminal user interfaces.
module TUIUtil
  VERSION = {{ `shards version "#{__DIR__}"`.chomp.stringify }}
end

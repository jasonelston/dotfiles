-- Migrated from ~/.tmux.conf
rex.bind("ctrl+b>r", "client.config.reload")
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" })
rex.bind("ctrl+b>ctrl+s", "pane.send_key", { key = "ctrl+b" })

rex.action{
  name = "stop_reading_aloud",
  title = "Stop Reading Aloud",
  run = function()
    rex.exec{ "pkill", "-x", "say" }
  end,
}
rex.bind("ctrl+b>shift+s", "stop_reading_aloud")

-- Migrated from iTerm2 GlobalKeyMap
rex.bind("alt+enter", "pane.send_key", { key = "ctrl+j" })

-- Migrated from iTerm2 profile "Catppuccin" Keyboard Map
rex.bind("cmd+left", "pane.send_key", { key = "ctrl+a" })
rex.bind("cmd+right", "pane.send_key", { key = "ctrl+e" })
rex.bind("cmd+backspace", "pane.send_key", { key = "ctrl+u" })
rex.bind("delete", "pane.send_key", { key = "ctrl+d" })
rex.bind("[NumpadEnter]", "pane.send_key", { key = "enter" })
rex.bind("[Numpad0]", "pane.send_key", { key = "0" })
rex.bind("[Numpad1]", "pane.send_key", { key = "1" })
rex.bind("[Numpad2]", "pane.send_key", { key = "2" })
rex.bind("[Numpad3]", "pane.send_key", { key = "3" })
rex.bind("[Numpad4]", "pane.send_key", { key = "4" })
rex.bind("[Numpad5]", "pane.send_key", { key = "5" })
rex.bind("[Numpad6]", "pane.send_key", { key = "6" })
rex.bind("[Numpad7]", "pane.send_key", { key = "7" })
rex.bind("[Numpad8]", "pane.send_key", { key = "8" })
rex.bind("[Numpad9]", "pane.send_key", { key = "9" })
rex.bind("[NumpadSubtract]", "pane.send_key", { key = "-" })
rex.bind("[NumpadAdd]", "pane.send_key", { key = "shift+=" })
rex.bind("[NumpadMultiply]", "pane.send_key", { key = "shift+8" })
rex.bind("[NumpadDivide]", "pane.send_key", { key = "/" })
rex.bind("[NumpadDecimal]", "pane.send_key", { key = "." })

-- Let cmd+enter reach the terminal, where Claude Code uses it to send the
-- message (~/.claude/keybindings.json). cmd+shift+enter opens a pane instead.
-- This replaces the cmd+shift+enter default, pane.zoom.
rex.unbind("cmd+enter")
rex.bind("cmd+shift+enter", "pane.split.auto")

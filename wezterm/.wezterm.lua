local wezterm = require 'wezterm'
local config = wezterm.config_builder()
local act = wezterm.action

config.font = wezterm.font_with_fallback {
  'D2Coding',
}

config.font_size = 18.0

config.window_frame = {
  font_size = 18.0,
}

wezterm.on('format-tab-title', function(tab, tabs, panes, config, hover, max_width)
  local title = tab.active_pane.title
  local hostname = title:match('@([^:]+):')

  return hostname or title
end)

return config

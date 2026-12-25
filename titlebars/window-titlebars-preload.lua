-- Load the titlebar plugin at session start without configuring it.
--
-- A loaded but unconfigured plugin draws nothing (its `enabled` is off by
-- default), and keeping it in memory means toggling bars on later is just a
-- config reload instead of a plugin load — which is what made the hotkey feel
-- stuck the first time it was pressed after login.
hl.plugin.load("/usr/lib/omarchy-hyprland-titlebars/titlebars.so")

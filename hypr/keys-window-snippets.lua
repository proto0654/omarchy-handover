-- Сниппеты для ~/.config/hypr/autostart.lua и ~/.config/hypr/bindings.lua:
-- шпаргалка Omarchy (keys-window) и живая карта клавиш herdr
-- (herdr-keys-window) живут окнами в Quake-консоли special:qconsole.
-- Требуются: jq, foot и скрипт herdr-keys из репозитория omarchy-tweaks
-- (часть herdr-keys). Пути через $HOME — подставь свой, если запускаешь не из sh.

-- ==== в ~/.config/hypr/autostart.lua ====
-- Шпаргалка шорткатов сразу в Quake-консоли: окно тихое, консоль не показывается,
-- пока её не вызовут.
-- hl.exec_cmd("$HOME/.local/bin/keys-window --start", { workspace = "special:qconsole silent" })
-- Рядом — живая панель клавиш herdr (второе окно в ту же консоль):
-- hl.exec_cmd("$HOME/.local/bin/herdr-keys-window --start", { workspace = "special:qconsole silent" })

-- ==== в ~/.config/hypr/bindings.lua ====
-- Шпаргалка: SUPER+K опускает/убирает консоль уже со списком (окно живёт с логина).
-- o.rebind("SUPER + K", "Шорткаты в консоли", "$HOME/.local/bin/keys-window")
-- o.bind("SUPER + SHIFT + K", "Шорткаты оверлеем", "omarchy-menu-keybindings")
-- Клавиши herdr отдельным окном в той же консоли (SUPER + ~ = SUPER+SHIFT+`):
-- o.rebind("SUPER + SHIFT + code:49", "Клавиши herdr в консоли", "$HOME/.local/bin/herdr-keys-window")
-- После правки: hyprctl reload && hyprctl configerrors

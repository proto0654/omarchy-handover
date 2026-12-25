-- Workspace Switcher (плагин io.github.antoniowav.workspace-switcher).
--
-- Это файл-флаг с постоянным смыслом: пока он лежит в
-- ~/.local/state/omarchy/toggles/hypr/, Hyprland подключает проводку плагина
-- при каждой загрузке конфига — Super+Tab / Super+Shift+Tab, отпускание Super
-- и трёхпальцевые свайпы вверх-вниз. Файла нет — и Super+Tab снова штатный
-- «следующий воркспейс», а свайпы ничего не открывают.
--
-- Отсюда он не грузится напрямую: рабочая копия появляется и исчезает через
-- omarchy-toggle-workspace-switcher (тот же приём, что у window-titlebars).

local WIRING = (os.getenv("HOME") or "")
  .. "/.config/omarchy/plugins/io.github.antoniowav.workspace-switcher/hypr/workspace-switcher.lua"

-- Плагин могли удалить: без его файла проводки молча ничего не подключаем.
local wiring = io.open(WIRING, "r")
if not wiring then return end
wiring:close()

dofile(WIRING)

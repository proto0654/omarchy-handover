#!/bin/bash
# Установка твиков бара и меню Omarchy из omarchy-handover.
# Копирует плагины в ~/.config/omarchy/plugins, скрипты в ~/.local/bin,
# пример настроек обзора воркспейсов. shell.json/shell.toml не трогает.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy"
bin="${HOME}/.local/bin"
dry=0
uninstall=0
with_menu=0

usage() {
  cat <<'EOF'
Usage: ./install.sh [--dry-run] [--uninstall] [--with-menu]

  (no flags)     плагины бара, скрипты, workspace-switcher.json, toggle-флаг
  --with-menu    дополнительно omarchy-menu.jsonc в extensions/ (с бэкапом)
  --dry-run      показать, что будет сделано, ничего не менять
  --uninstall    убрать плагины и скрипты, установленные этим скриптом
  -h, --help     эта справка

Не трогает: ~/.config/omarchy/shell.json, ~/.config/omarchy/shell.toml,
~/.config/hypr/*, ~/.config/herdr/*. Их правь по README/AGENTS.md.
EOF
}

for a in "$@"; do
  case "$a" in
    --dry-run) dry=1 ;;
    --uninstall) uninstall=1 ;;
    --with-menu) with_menu=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Неизвестный флаг: $a" >&2; usage >&2; exit 2 ;;
  esac
done

run() {
  if (( dry )); then printf '  [dry-run] %s\n' "$*"; else eval "$@"; fi
}

plugins=(proto.agents proto.herdr-agents proto.dock proto.body-debugger io.github.antoniowav.workspace-switcher)
scripts=(omarchy-bar-scale omarchy-toggle-workspace-switcher keys-window herdr-keys-window incy-tunnel-restart)
sw_plugin="/opt/superwhisper/assets/omarchy-plugin/superwhisper-panel"

if (( uninstall )); then
  for p in "${plugins[@]}"; do
    [[ -e "$conf/plugins/$p" ]] || continue
    run "rm -rf $(printf '%q' "$conf/plugins/$p")"
    echo "снят плагин $p"
  done
  for s in "${scripts[@]}"; do
    [[ -e "$bin/$s" ]] || continue
    run "rm -f $(printf '%q' "$bin/$s")"
    echo "снят скрипт $s"
  done
  [[ -e "$conf/toggles/workspace-switcher.lua" ]] && run "rm -f $(printf '%q' "$conf/toggles/workspace-switcher.lua")"
  if [[ -L "$conf/plugins/superwhisper-panel" ]]; then run "rm -f $(printf '%q' "$conf/plugins/superwhisper-panel")"; fi
  echo "Готово. shell.json/shell.toml и omarchy-menu.jsonc не тронуты."
  exit 0
fi

ts="$(date +%s)"

# 1. Плагины
mkdir -p "$conf/plugins"
for p in "${plugins[@]}"; do
  src="$repo/plugins/$p"
  dst="$conf/plugins/$p"
  [[ -d "$src" ]] || { echo "нет $src" >&2; exit 1; }
  if [[ -e "$dst" ]]; then
    run "mv $(printf '%q' "$dst") $(printf '%q' "$dst.bak.$ts")"
    echo "плагин $p уже был — сохранён в $dst.bak.$ts"
  fi
  run "cp -a $(printf '%q' "$src") $(printf '%q' "$dst")"
  echo "плагин $p → $dst"
done

# 2. Скрипты
for s in "${scripts[@]}"; do
  src="$repo/bin/$s"
  [[ -f "$src" ]] || { echo "нет $src" >&2; exit 1; }
  run "install -Dm755 $(printf '%q' "$src") $(printf '%q' "$bin/$s")"
  echo "скрипт $s → $bin/$s"
done

# 2b. Панель Superwhisper — симлинк на файлы самого приложения (если оно установлено)
if [[ -d "$sw_plugin" && ! -e "$conf/plugins/superwhisper-panel" ]]; then
  run "ln -s $(printf '%q' "$sw_plugin") $(printf '%q' "$conf/plugins/superwhisper-panel")"
  echo "superwhisper-panel → симлинк на $sw_plugin"
elif [[ -d "$sw_plugin" ]]; then
  echo "superwhisper-panel уже есть — оставлен как был"
else
  echo "superwhisper-panel: /opt/superwhisper не найден — пропущено (поставится с Superwhisper)"
fi

# 3. Настройки обзора воркспейсов
mkdir -p "$conf/toggles"
if [[ ! -e "$conf/workspace-switcher.json" ]]; then
  run "install -Dm644 $(printf '%q' "$repo/bar/workspace-switcher.json") $(printf '%q' "$conf/workspace-switcher.json")"
  echo "workspace-switcher.json → $conf/workspace-switcher.json"
else
  echo "workspace-switcher.json уже есть — оставлен как был (пример в bar/workspace-switcher.json)"
fi
run "install -Dm644 $(printf '%q' "$repo/config/toggles/workspace-switcher.lua") $(printf '%q' "$conf/toggles/workspace-switcher.lua")"
echo "toggle-флаг обзора → $conf/toggles/workspace-switcher.lua"

# 4. Меню (по флагу)
if (( with_menu )); then
  mkdir -p "$conf/extensions"
  if [[ -e "$conf/extensions/omarchy-menu.jsonc" ]]; then
    run "cp -a $(printf '%q' "$conf/extensions/omarchy-menu.jsonc") $(printf '%q' "$conf/extensions/omarchy-menu.jsonc.bak.$ts")"
    echo "старый omarchy-menu.jsonc сохранён в extensions/omarchy-menu.jsonc.bak.$ts"
  fi
  run "install -Dm644 $(printf '%q' "$repo/bar/omarchy-menu.jsonc") $(printf '%q' "$conf/extensions/omarchy-menu.jsonc")"
  echo "omarchy-menu.jsonc → $conf/extensions/omarchy-menu.jsonc (проверь строки про keys-window и INCY)"
fi

cat <<EOF

Дальше вручную:
- shell.json: добавь в bar.layout виджеты {"id":"proto.agents"},
  {"id":"proto.herdr-agents"}, {"id":"proto.body-debugger"}; штатные
  omarchy.agents/omarchy.dock — в disabledPlugins (пример: bar/shell.json).
- shell.toml: [font] base-size = 18 (или omarchy-bar-scale 150),
  [bar]/[spacing] scale-with-font = true (пример: bar/shell.toml).
- Перезапусти оболочку/сессию (или omarchy shell restart, если есть).
Проверка: bash "$repo/verify.sh"
EOF

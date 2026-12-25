#!/bin/bash
# Проверка установленных частей omarchy-handover.
set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy"
bin="${HOME}/.local/bin"
fail=0

ok()  { printf 'OK    %s\n' "$*"; }
bad() { printf 'FAIL  %s\n' "$*"; fail=1; }

for p in proto.agents proto.herdr-agents proto.dock proto.body-debugger io.github.antoniowav.workspace-switcher; do
  if [[ -f "$conf/plugins/$p/manifest.json" ]]; then ok "плагин $p"; else bad "плагин $p не установлен ($conf/plugins/$p)"; fi
done
for s in omarchy-bar-scale omarchy-toggle-workspace-switcher keys-window herdr-keys-window incy-tunnel-restart; do
  if [[ -x "$bin/$s" ]]; then ok "скрипт $s"; else bad "скрипт $s не установлен ($bin/$s)"; fi
done
if [[ -e "$conf/plugins/superwhisper-panel" ]]; then ok "плагин superwhisper-panel"; else echo "WARN  superwhisper-panel не установлен (нужен Superwhisper или ./install.sh при установленном /opt/superwhisper)"; fi
[[ -f "$conf/toggles/workspace-switcher.lua" ]] && ok "toggle-флаг обзора" || bad "нет $conf/toggles/workspace-switcher.lua"

if [[ -f "$conf/shell.toml" ]] && grep -qE '^[[:space:]]*base-size[[:space:]]*=' "$conf/shell.toml"; then
  v=$(awk '/^[[:space:]]*\[/{f=($0 ~ /^[[:space:]]*\[font\]/)} f && /base-size/{sub(/^[^=]*=[[:space:]]*/,""); print; exit}' "$conf/shell.toml")
  ok "shell.toml base-size = $v"
else
  echo "WARN  shell.toml: base-size не задан (пример в bar/shell.toml)"
fi

if command -v omarchy-bar-scale >/dev/null 2>&1 || [[ -x "$bin/omarchy-bar-scale" ]]; then
  echo "      omarchy-bar-scale: $("$bin/omarchy-bar-scale" 2>/dev/null || echo '?')"
fi
if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  if hyprctl configerrors >/dev/null 2>&1; then ok "hyprctl configerrors пуст"; else bad "hyprctl configerrors есть ошибки"; fi
else
  echo "WARN  нет сеансового окружения Hyprland — проверка конфига пропущена"
fi

[[ $fail -eq 0 ]] && echo "Итог: OK" || echo "Итог: FAIL"
exit $fail

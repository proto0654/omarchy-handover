#!/bin/bash
# Переход к агенту Herdr из виджета: фокус панели на сервере + подъём окна
# терминала, в котором живёт клиент Herdr. Печатает одну JSON-строку, код 0.
# Deep-link в Herdr нет, поэтому «открыть агента» = этот фокус.

set -u

pane_id="${1:-}"

fail() {
  printf '{"ok":false,"error":%s}\n' "$(printf '%s' "$1" | /usr/bin/python3 -c 'import json,sys;print(json.dumps(sys.stdin.read(),ensure_ascii=False))' 2>/dev/null || printf '"ошибка"')"
  exit 0
}

[ -n "$pane_id" ] || fail "не указана панель Herdr"

HERDR_BIN=/usr/bin/herdr
[ -x "$HERDR_BIN" ] || HERDR_BIN=$(command -v herdr)
[ -n "$HERDR_BIN" ] || fail "herdr не найден в PATH"

# 1. Фокус самой панели: сервер переключит вкладку/воркспейс, а клиент отметит
#    панель просмотренной (это же снимает «готово» с лампы).
raw=$(timeout 3 "$HERDR_BIN" agent focus "$pane_id" 2>&1)
if [ $? -ne 0 ]; then
  msg=$(printf '%s' "$raw" | /usr/bin/python3 -c 'import json,sys
try:
    print(json.load(sys.stdin).get("error",{}).get("message",""))
except Exception:
    print("")' 2>/dev/null)
  [ -n "$msg" ] || msg=$(printf '%s' "$raw" | head -c 160)
  fail "Herdr не принял фокус: ${msg:-код ошибки}"
fi

# 2. Окно терминала. Herdr крутится в foot, но поднимать надо именно то окно,
#    где запущен клиент Herdr, — иначе при двух терминалах откроется чужой.
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
for candidate in "${XDG_RUNTIME_DIR}"/hypr/*/; do
  [ -d "$candidate" ] && export HYPRLAND_INSTANCE_SIGNATURE="$(basename "$candidate")"
done
[ -n "${WAYLAND_DISPLAY:-}" ] || export WAYLAND_DISPLAY=wayland-1

/usr/bin/python3 - "$pane_id" <<'PY'
import json
import os
import subprocess
import sys

pane_id = sys.argv[1]


def emit(doc):
    print(json.dumps(doc, ensure_ascii=False))
    sys.exit(0)


def comm(pid):
    try:
        with open("/proc/%d/comm" % pid) as fh:
            return fh.read().strip()
    except Exception:
        return ""


def ppid(pid):
    try:
        with open("/proc/%d/stat" % pid) as fh:
            return int(fh.read().split()[3])
    except Exception:
        return 0


def cmdline(pid):
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as fh:
            return fh.read().replace(b"\0", b" ").decode("utf-8", "replace").strip()
    except Exception:
        return ""


# pid-ы окон: hyprctl отдаёт pid клиента, нам нужен foot, внутри которого
# живёт процесс-клиент herdr (сервер "herdr server" не в счёт).
try:
    clients = json.loads(subprocess.run(["hyprctl", "clients", "-j"],
                                        capture_output=True, text=True, timeout=3).stdout)
except Exception as exc:
    emit({"ok": False, "error": "hyprctl не ответил: %s" % exc})

terminals = [c for c in clients if (c.get("class") or "") in ("foot", "Alacritty",
                                                              "kitty", "com.mitchellh.ghostty")]
terminal_pids = {int(c.get("pid") or 0): c for c in terminals}

herdr_client_pids = []
for entry in os.listdir("/proc"):
    if not entry.isdigit():
        continue
    pid = int(entry)
    if comm(pid) != "herdr" and comm(pid) != "herdr-app":
        continue
    if " server" in " " + cmdline(pid):
        continue
    herdr_client_pids.append(pid)

window = None
for pid in herdr_client_pids:
    walker = ppid(pid)
    depth = 0
    while walker > 1 and depth < 6:
        if walker in terminal_pids:
            window = terminal_pids[walker]
            break
        walker = ppid(walker)
        depth += 1
    if window is not None:
        break

if window is None and len(terminals) == 1:
    window = terminals[0]
if window is None:
    emit({"ok": False, "pane": pane_id,
          "error": "панель переключена, но окно Herdr не найдено — открой его сам"})

address = str(window.get("address") or "")
result = subprocess.run(
    ["hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:%s" })' % address],
    capture_output=True, text=True, timeout=3)
if result.returncode != 0 or "ok" not in (result.stdout or "").lower():
    emit({"ok": False, "pane": pane_id,
          "error": "фокус окна не удался: %s" % ((result.stdout or result.stderr or "").strip()[:120])})
emit({"ok": True, "pane": pane_id, "focused": address})
PY

#!/bin/bash
# Состояние агентов для виджета Omarchy (proto.herdr-agents):
#   1) агенты Herdr — из живого снимка `herdr api snapshot`
#      (работает / ждёт подтверждения / готово / простой);
#   2) сессии других харнесов (opencode) — из их собственной базы;
#   3) живые процессы codex/claude вне Herdr — только факт запуска, без статуса.
# Печатает одну JSON-строку и завершается кодом 0 даже при ошибке.
# Herdr читается только на чтение: ни сервер, ни панели не трогаются.

set -u

# Системный python: venv из PATH грузится втрое дольше, а зависимостей у скрипта нет.
PY_BIN=/usr/bin/python3
[ -x "$PY_BIN" ] || PY_BIN=$(command -v python3)

exec timeout 6 "$PY_BIN" - <<'PY'
import datetime
import json
import os
import sqlite3
import subprocess
import sys

HOME = os.path.expanduser("~")
NOW = datetime.datetime.now(datetime.timezone.utc)


def envelope(**kwargs):
    out = {"version": 4, "state": "unavailable", "working": 0, "waiting": 0,
           "done": 0, "done_mine": 0, "unknown": 0, "idle": 0,
           "total": 0, "shown": 0, "items": [], "error": "",
           "others": [], "others_total": 0, "others_error": "",
           "herdr_version": "",
           "snapshot": NOW.isoformat(timespec="seconds")}
    out.update(kwargs)
    print(json.dumps(out, ensure_ascii=False))
    sys.exit(0)


def run(cmd, timeout=3):
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return proc.returncode, proc.stdout, proc.stderr
    except FileNotFoundError:
        return 127, "", "herdr не найден в PATH"
    except Exception as exc:
        return 1, "", str(exc)


LABEL = {"waiting": "ждёт ответа", "working": "работает", "done": "готово",
         "idle": "простой", "unknown": "не классифицирован"}
PRIORITY = ["waiting", "working", "done", "unknown", "idle"]
SHOWN = 10
OTHERS_SHOWN = 4


def parse_ts(value):
    """ISO-строка с явным смещением -> aware datetime; иначе None."""
    if not value:
        return None
    text = str(value).replace("Z", "+00:00")
    try:
        parsed = datetime.datetime.fromisoformat(text)
    except Exception:
        return None
    return parsed if parsed.tzinfo is not None else None


def iso_from_ms(ms):
    try:
        return datetime.datetime.fromtimestamp(int(ms) / 1000,
                                              datetime.timezone.utc).isoformat(timespec="seconds")
    except Exception:
        return ""


# ------------------------------------------------------- агенты Herdr
herdr = os.environ.get("HERDR_BIN") or "herdr"
code, out, err = run([herdr, "api", "snapshot"])
if code != 0:
    detail = ""
    for blob in (err, out):
        try:
            detail = json.loads(blob).get("error", {}).get("message", "")
        except Exception:
            detail = ""
        if detail:
            break
    if not detail:
        detail = (err or out or "").strip()[:200] or ("код " + str(code))
    envelope(error="Herdr не отвечает: " + detail)

try:
    snapshot = (json.loads(out) or {}).get("result", {}).get("snapshot", {})
except Exception as exc:
    envelope(error="Снимок Herdr не разобран: %s" % exc)

workspaces = {w.get("workspace_id"): w.get("label", "")
              for w in (snapshot.get("workspaces") or []) if isinstance(w, dict)}
tabs = {t.get("tab_id"): t.get("label", "")
        for t in (snapshot.get("tabs") or []) if isinstance(t, dict)}
# Счётчик переключений состояния есть только в списке агентов, не в панелях.
agent_seq = {a.get("pane_id"): a.get("state_change_seq")
             for a in (snapshot.get("agents") or []) if isinstance(a, dict)}

# Отметка «в этом состоянии с …»: сервер не хранит времени перехода, поэтому
# первый опрос, увидевший состояние, и есть начало. Кэш переживает перезапуск
# виджета, иначе все строки выглядели бы свежими после каждого рестарта шелла.
cache_path = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.join(HOME, ".cache")),
                          "proto.herdr-agents", "panes.json")
cached = {}
try:
    with open(cache_path) as fh:
        loaded = json.load(fh)
    if isinstance(loaded, dict) and isinstance(loaded.get("panes"), dict):
        cached = loaded["panes"]
except Exception:
    cached = {}

fresh_cache = {}
rows = []
for pane in (snapshot.get("panes") or []):
    if not isinstance(pane, dict):
        continue
    agent = pane.get("agent") or ""
    if not agent:
        continue  # обычный терминал без агента — не наша забота
    status = pane.get("agent_status") or "unknown"
    if status == "blocked":
        state = "waiting"
    elif status == "working":
        state = "working"
    elif status == "done":
        state = "done"
    elif status == "idle":
        state = "idle"
    else:
        state = "unknown"  # агент есть, но Herdr не смог классифицировать
    pane_id = str(pane.get("pane_id") or "")
    key = str(pane.get("workspace_id") or "") + "/" + pane_id
    entry = cached.get(key)
    if isinstance(entry, dict) and entry.get("state") == state and entry.get("since"):
        since = str(entry["since"])
    else:
        since = NOW.isoformat(timespec="seconds")
    fresh_cache[key] = {"state": state, "since": since}
    tokens_meta = pane.get("tokens") if isinstance(pane.get("tokens"), dict) else {}
    model = tokens_meta.get("model") if isinstance(tokens_meta.get("model"), str) else ""
    workspace_id = str(pane.get("workspace_id") or "")
    directory = str(pane.get("foreground_cwd") or pane.get("cwd") or "")
    title = (pane.get("terminal_title_stripped") or pane.get("terminal_title") or "").strip()
    rows.append({
        "pane_id": pane_id,
        "workspace_id": workspace_id,
        "tab_id": str(pane.get("tab_id") or ""),
        "project": workspaces.get(workspace_id, "") or os.path.basename(directory.rstrip("/")),
        "tab": tabs.get(str(pane.get("tab_id") or ""), ""),
        "dir": directory,
        "title": title or (agent + " без заголовка"),
        "provider": str(agent),
        "model": model,
        "state": state,
        "label": LABEL[state],
        "since": since,
        "seq": int(agent_seq.get(pane_id) or 0),
        # Herdr сам говорит «blocked» = распознан диалог подтверждения/вопроса.
        "approvals": 1 if state == "waiting" else 0,
        # Hermes в панели Herdr — это он сам, а не рабочая задача: его «готово»
        # не должно поднимать лампу.
        "mine": str(agent) == "hermes",
        "tokens": {},
        "context": None,
    })

try:
    os.makedirs(os.path.dirname(cache_path), exist_ok=True)
    tmp = cache_path + ".tmp"
    with open(tmp, "w") as fh:
        json.dump({"version": 1, "panes": fresh_cache}, fh)
    os.replace(tmp, cache_path)
except Exception:
    pass  # кэш — удобство, не условие работы виджета

counts = {state: 0 for state in PRIORITY}
done_mine = 0
for row in rows:
    if row["state"] == "done" and row["mine"]:
        done_mine += 1
    else:
        counts[row["state"]] += 1

# Сначала свежие, потом (устойчивой сортировкой) по приоритету: в панель
# попадают именно те строки, которые важны, а не первые попавшиеся.
rows.sort(key=lambda r: r["seq"], reverse=True)
rows.sort(key=lambda r: r["since"] or "", reverse=True)
rows.sort(key=lambda r: PRIORITY.index(r["state"]))

lamp = "none"
for candidate in ("waiting", "working", "done"):
    if counts[candidate]:
        lamp = candidate
        break

# --------------------------------------- сессии других харнесов: opencode
others = []
others_error = ""
herdr_dirs = set()
for row in rows:
    if row["dir"]:
        herdr_dirs.add(os.path.realpath(row["dir"]))
oc_db = os.path.join(HOME, ".local/share/opencode/opencode.db")
if os.path.exists(oc_db):
    try:
        con = sqlite3.connect("file:%s?mode=ro" % oc_db, uri=True, timeout=1)
        cutoff = int((NOW - datetime.timedelta(hours=48)).timestamp() * 1000)
        # В новых версиях opencode у сессии есть счётчики токенов; в старых —
        # нет, и тогда просто показываем без них.
        base_sql = ("select title, directory, model, time_updated, time_busy, time_idle, "
                    "idle_outcome, parent_id%s from session_v2 "
                    "where time_archived is null and time_updated > ? "
                    "order by time_updated desc limit 12")
        try:
            oc_rows = list(con.execute(base_sql % ", tokens_input, tokens_output, tokens_cache_read",
                                       (cutoff,)))
        except sqlite3.OperationalError:
            oc_rows = [row + (0, 0, 0) for row in con.execute(base_sql % "", (cutoff,))]
        for (title, directory, model_json, updated, busy, idle, outcome,
             parent_id, tok_in, tok_out, tok_cache) in oc_rows:
            busy = int(busy or 0)
            idle = int(idle or 0)
            if busy > idle:
                state, label = "working", "работает"
            elif outcome in ("succeeded", "completed"):
                state, label = "done", "готово"
            elif outcome in ("failed", "error"):
                state, label = "failed", "ошибка"
            else:
                continue
            # Та же сессия уже видна как агент Herdr — второй строки не надо.
            try:
                if directory and os.path.realpath(str(directory)) in herdr_dirs:
                    continue
            except Exception:
                pass
            try:
                model = (json.loads(model_json) or {}).get("id") or ""
            except Exception:
                model = ""
            others.append({
                "source": "opencode",
                "dir": str(directory or ""),
                "project": os.path.basename(str(directory).rstrip("/")),
                "title": title or "сессия без названия",
                "model": model,
                "state": state,
                "label": label,
                "since": iso_from_ms(updated),
                "child": bool(parent_id),
                "approvals": 0,
                "tokens": {"input": int(tok_in or 0), "output": int(tok_out or 0),
                           "cached": int(tok_cache or 0), "reasoning": 0},
                "context": None,
            })
        con.close()
    except Exception as exc:
        others_error = "база opencode не прочитана: %s" % exc

# ------------------------------- живые процессы харнесов вне Herdr (без статуса)
def ancestors(pid, depth=5):
    names = []
    try:
        with open("/proc/%d/stat" % pid) as fh:
            ppid = int(fh.read().split()[3])
    except Exception:
        return names
    for _ in range(depth):
        if ppid <= 1:
            break
        try:
            with open("/proc/%d/comm" % ppid) as fh:
                names.append(fh.read().strip())
            with open("/proc/%d/stat" % ppid) as fh:
                ppid = int(fh.read().split()[3])
        except Exception:
            break
    return names

TARGETS = {"codex", "claude", "opencode.exe", "opencode", "opencode-cli"}
SKIP_ARGS = ("app-server", "--service", "serve", "code-mode-host", "--type=")
known = {(o["project"], o["state"]) for o in others}
for entry in os.listdir("/proc"):
    if not entry.isdigit():
        continue
    pid = int(entry)
    try:
        with open("/proc/%d/comm" % pid) as fh:
            comm = fh.read().strip()
    except Exception:
        continue
    if comm not in TARGETS:
        continue
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as fh:
            cmdline = fh.read().replace(b"\0", b" ").decode("utf-8", "replace")
    except Exception:
        continue
    if any(token in cmdline for token in SKIP_ARGS):
        continue
    # Агент в панели Herdr уже учтён выше — второй раз не считаем.
    if any("herdr" in name for name in ancestors(pid)):
        continue
    try:
        cwd = os.readlink("/proc/%d/cwd" % pid)
    except Exception:
        cwd = ""
    project = os.path.basename(cwd.rstrip("/")) if cwd else "?"
    if (project, "working") in known:
        continue
    others.append({
        "source": comm.replace(".exe", ""),
        "project": project,
        "title": cwd or cmdline.strip()[:80],
        "model": "",
        "state": "unknown",
        "label": "запущен, статус недоступен",
        "since": "",
        "child": False,
        "approvals": 0,
    })

ORDER = {"working": 0, "failed": 1, "unknown": 2, "done": 3}
others.sort(key=lambda o: (ORDER.get(o["state"], 9), "" if o["state"] == "working" else o["since"]))
others_total = len(others)

envelope(state=lamp, working=counts["working"], waiting=counts["waiting"],
         done=counts["done"], done_mine=done_mine,
         unknown=counts["unknown"], idle=counts["idle"],
         total=len(rows), shown=min(len(rows), SHOWN),
         items=rows[:SHOWN],
         others=others[:OTHERS_SHOWN], others_total=others_total,
         others_error=others_error,
         herdr_version=str(snapshot.get("version") or ""))
PY

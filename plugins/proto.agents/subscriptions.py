#!/usr/bin/env python3
"""Subscription expiry/renewal dates for the Agents panel.

Prints one JSON object: {"chatgpt": {"title","text","error"},
"opencode": {...}}. Cached in ~/.cache/proto.agents/subs.json for an hour —
the panel calls this on open and on manual refresh, not on a timer.
Never fails: a failed fetch keeps the previous value and reports the error.
"""
import base64
import datetime
import fcntl
import json
import os
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
TTL = 3600
MSK = datetime.timezone(datetime.timedelta(hours=3))
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.join(HOME, ".cache")),
                     "proto.agents", "subs.json")


def http_json(url, headers, timeout=3, data=None):
    # curl, not urllib: python's TLS handshake times out on this network.
    cmd = ["curl", "-sS", "--fail", "-m", str(timeout), "-H", "Accept: application/json"]
    for name, value in headers.items():
        cmd += ["-H", "%s: %s" % (name, value)]
    if data is not None:
        cmd += ["--data-binary", data.decode()]
    cmd.append(url)
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout + 1)
    if proc.returncode != 0:
        detail = (proc.stderr or "curl код %d" % proc.returncode).strip().splitlines()
        raise RuntimeError((detail[-1] if detail else "curl")[:100])
    return json.loads(proc.stdout)


def fmt_msk(iso):
    try:
        t = datetime.datetime.fromisoformat(str(iso).replace("Z", "+00:00"))
        if t.tzinfo is None:
            t = t.replace(tzinfo=datetime.timezone.utc)
        return t.astimezone(MSK).strftime("%d.%m %H:%M")
    except Exception:
        return ""


def jwt_exp(token):
    try:
        part = str(token).split(".")[1]
        part += "=" * (-len(part) % 4)
        return int(json.loads(base64.urlsafe_b64decode(part)).get("exp") or 0)
    except Exception:
        return 0


def fetch_chatgpt():
    path = os.path.join(HOME, ".codex", "auth.json")
    with open(path) as fh:
        auth = json.load(fh)
    tokens = auth.get("tokens") or {}
    access = str(tokens.get("access_token") or "")
    account = str(tokens.get("account_id") or "")
    now = time.time()
    if not access or jwt_exp(access) - now < 300:
        # Access token lives ~10 days; refresh_token is single-use, so take
        # the same lock file Codex CLI uses and re-read after locking.
        with open(path + ".lock", "a+") as lock:
            try:
                fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
            except Exception:
                pass
            with open(path) as fh:
                auth = json.load(fh)
            tokens = auth.get("tokens") or {}
            access = str(tokens.get("access_token") or "")
            account = str(tokens.get("account_id") or account)
            if not access or jwt_exp(access) - now < 300:
                rt = str(tokens.get("refresh_token") or "")
                if not rt:
                    raise RuntimeError("нет refresh_token")
                body = urllib_encode({
                    "grant_type": "refresh_token",
                    "refresh_token": rt,
                    "client_id": "app_EMoamEEZ73f0CkXaXp7hrann",
                })
                payload = http_json(
                    "https://auth.openai.com/oauth/token",
                    {"Content-Type": "application/x-www-form-urlencoded"},
                    timeout=4, data=body)
                new_access = str(payload.get("access_token") or "").strip()
                if not new_access:
                    raise RuntimeError("пустой access_token")
                tokens = dict(tokens)
                tokens["access_token"] = new_access
                if payload.get("refresh_token"):
                    tokens["refresh_token"] = str(payload["refresh_token"]).strip()
                if payload.get("id_token"):
                    tokens["id_token"] = payload["id_token"]
                auth = dict(auth)
                auth["tokens"] = tokens
                auth["last_refresh"] = datetime.datetime.now(
                    datetime.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")
                tmp = path + ".tmp"
                with open(tmp, "w") as fh:
                    json.dump(auth, fh)
                os.chmod(tmp, 0o600)
                os.replace(tmp, path)
                access = new_access
    headers = {"Authorization": "Bearer " + access, "User-Agent": "Mozilla/5.0"}
    if account:
        headers["ChatGPT-Account-Id"] = account
    url = "https://chatgpt.com/backend-api/subscriptions"
    if account:
        url += "?account_id=" + account
    ent = (http_json(url, headers, timeout=3) or {}).get("entitlement") or {}
    raw_plan = str(ent.get("subscription_plan") or "")
    names = {"chatgptplusplan": "Plus", "chatgptproplan": "Pro",
             "chatgptteamplan": "Team", "chatgptenterpriseplan": "Enterprise"}
    title = "ChatGPT " + (names.get(raw_plan) or raw_plan or "подписка")
    if not ent.get("has_active_subscription"):
        return {"title": title, "text": "нет активной подписки"}
    parts = []
    if ent.get("cancels_at"):
        parts.append("отменена, до " + fmt_msk(ent.get("cancels_at")))
    elif ent.get("expires_at"):
        parts.append("до " + fmt_msk(ent.get("expires_at")))
    if not parts and ent.get("renews_at"):
        parts.append("продление " + fmt_msk(ent.get("renews_at")))
    if not parts:
        parts.append("активна")
    return {"title": title, "text": " · ".join(parts)}


def urllib_encode(values):
    import urllib.parse
    return urllib.parse.urlencode(values).encode()


def fetch_opencode():
    db = os.path.join(HOME, ".local", "share", "opencode", "opencode.db")
    import sqlite3
    con = sqlite3.connect("file:%s?mode=ro" % db, uri=True, timeout=1)
    try:
        row = con.execute(
            "select json_extract(value,'$.key') from credential "
            "where integration_id='opencode-go' limit 1").fetchone()
    finally:
        con.close()
    key = str(row[0]) if row and row[0] else ""
    if not key:
        raise RuntimeError("нет ключа opencode-go")
    data = http_json("https://opencode.ai/inference/go/v1/usage",
                     {"Authorization": "Bearer " + key}, timeout=3)
    monthly = ((data or {}).get("usage") or {}).get("monthly") or {}
    if not monthly.get("resetsAt"):
        raise RuntimeError("нет даты конца цикла")
    return {"title": "OpenCode Go", "text": "до " + fmt_msk(monthly.get("resetsAt"))}


def main():
    cached = {}
    try:
        with open(CACHE) as fh:
            loaded = json.load(fh)
        if isinstance(loaded, dict) and isinstance(loaded.get("data"), dict):
            cached = loaded
    except Exception:
        cached = {}
    prev = cached.get("data") if isinstance(cached.get("data"), dict) else {}
    if cached and time.time() - float(cached.get("fetched_at") or 0) < TTL:
        data = {k: prev[k] for k in ("chatgpt", "opencode") if isinstance(prev.get(k), dict)}
        print(json.dumps(data, ensure_ascii=False))
        return
    data = {}
    for key, fetcher in (("chatgpt", fetch_chatgpt), ("opencode", fetch_opencode)):
        try:
            row = dict(fetcher())
            row["error"] = ""
        except Exception as exc:
            old = prev.get(key) if isinstance(prev.get(key), dict) else {}
            row = dict(old) if old else {"title": "ChatGPT" if key == "chatgpt" else "OpenCode Go", "text": ""}
            row["error"] = str(exc)[:100]
        data[key] = row
    try:
        os.makedirs(os.path.dirname(CACHE), exist_ok=True)
        tmp = CACHE + ".tmp"
        with open(tmp, "w") as fh:
            json.dump({"fetched_at": time.time(), "data": data}, fh)
        os.replace(tmp, CACHE)
    except Exception:
        pass
    print(json.dumps(data, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(json.dumps({"error": str(exc)[:120]}, ensure_ascii=False))

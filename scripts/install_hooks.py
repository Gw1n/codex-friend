#!/usr/bin/env python3
"""Подключает Codex Friend к пользовательскому hooks.json."""
import argparse
from datetime import datetime
import json
import os
from pathlib import Path
import shlex
import shutil
import tempfile

EVENTS = (
    "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
    "PermissionRequest", "Stop", "Interrupt", "SessionEnd",
)

def update_hooks(path, uninstall):
    original = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
    config = dict(original)
    hooks = dict(config.get("hooks", {}))
    bridge = Path(__file__).with_name("codex-friend-hook.py").resolve()
    command = "/usr/bin/python3 " + shlex.quote(str(bridge))

    for event in EVENTS:
        groups = []
        for group in hooks.get(event, []):
            handlers = [
                h for h in group["hooks"]
                if not str(h.get("command", "")).rstrip("'").endswith("/codex-friend-hook.py")
            ]
            if handlers:
                groups.append({**group, "hooks": handlers})
        if not uninstall:
            groups.append({"hooks": [{
                "type": "command", "command": command,
                "timeout": 55 if event == "PermissionRequest" else 3,
            }]})
        if groups:
            hooks[event] = groups
        else:
            hooks.pop(event, None)

    if hooks:
        config["hooks"] = hooks
    else:
        config.pop("hooks", None)
    if config == original:
        return

    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
        backup = path.with_name(f"{path.name}.bak-{stamp}")
        shutil.copy2(path, backup)
        print(f"Бэкап: {backup}")

    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as file:
        temporary = Path(file.name)
        try:
            json.dump(config, file, indent=2, ensure_ascii=False)
            file.write("\n")
            file.flush()
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--uninstall", action="store_true")
    args = parser.parse_args()
    base = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex").expanduser()
    update_hooks(base / "hooks.json", args.uninstall)
    if args.uninstall:
        print("Хуки Codex Friend удалены.")
    else:
        print("Хуки установлены. Открой новую сессию Codex и проверь их через /hooks.")

if __name__ == "__main__":
    main()

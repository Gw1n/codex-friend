#!/bin/bash
# Показывает карточку. Ответ печатается, команда не выполняется.
set -euo pipefail
cd "$(dirname "$0")"
echo "Ожидаю ответа в маскоте до 45 секунд…"
RESP=$(/usr/bin/python3 codex-friend-hook.py --demo <<'JSON'
{
  "hook_event_name":"PermissionRequest",
  "session_id":"demo-permission",
  "turn_id":"permission-1",
  "cwd":"/tmp/plant-scan",
  "tool_name":"Bash",
  "tool_input":{"command":"pytest -q","description":"Проверить тесты проекта"}
}
JSON
)
echo "Ответ для Codex: ${RESP:-<пусто, решение остаётся в Codex>}"
/usr/bin/python3 codex-friend-hook.py --demo <<'JSON'
{"hook_event_name":"SessionEnd","session_id":"demo-permission"}
JSON

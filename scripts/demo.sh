#!/bin/bash
# Две сессии, команда с ошибкой, успешный тест и готовый ответ.
set -euo pipefail
cd "$(dirname "$0")"
send() { /usr/bin/python3 codex-friend-hook.py --demo <<< "$1"; }

send '{"hook_event_name":"UserPromptSubmit","session_id":"demo-a","turn_id":"a-1","cwd":"/tmp/plant-scan","prompt":"Почини парсер датасета"}'
send '{"hook_event_name":"PreToolUse","session_id":"demo-a","turn_id":"a-1","tool_name":"apply_patch"}'
send '{"hook_event_name":"UserPromptSubmit","session_id":"demo-b","turn_id":"b-1","cwd":"/tmp/notebook","prompt":"Запусти проверку"}'
send '{"hook_event_name":"PreToolUse","session_id":"demo-b","turn_id":"b-1","tool_name":"Bash","tool_input":{"command":"pytest -q"}}'
echo "Две сессии работают."
sleep 2
send '{"hook_event_name":"PostToolUse","session_id":"demo-b","turn_id":"b-1","tool_name":"Bash","tool_response":{"exit_code":1}}'
sleep 2
send '{"hook_event_name":"PostToolUse","session_id":"demo-b","turn_id":"b-1","tool_name":"Bash","tool_input":{"command":"pytest -q"},"tool_response":{"exit_code":0}}'
sleep 2
send '{"hook_event_name":"Stop","session_id":"demo-a","turn_id":"a-1","last_assistant_message":"Парсер исправлен, проверки прошли."}'
send '{"hook_event_name":"Stop","session_id":"demo-b","turn_id":"b-1","last_assistant_message":"Все тесты прошли."}'
echo "Демо завершено. Сессии можно убрать из меню Codex Friend."

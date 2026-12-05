#!/usr/bin/env python3
"""Передаёт события Codex Friend через локальный сокет."""
import json
import os
import socket
import sys

SOCKET = f"/tmp/codex-friend-{os.getuid()}/events.sock"

def main():
    demo = sys.argv[1:] == ["--demo"]
    try:
        event = json.load(sys.stdin)
        permission = event.get("hook_event_name") == "PermissionRequest"
        if event.get("agent_id"):
            return 0
        # Сокращаем только данные для индикации. Тело запроса на разрешение
        # передаём целиком, чтобы решение принималось по полному действию.
        if not permission:
            for field in ("prompt", "last_assistant_message"):
                if isinstance(event.get(field), str):
                    event[field] = event[field][:2000]
            response = event.pop("tool_response", None)
            if isinstance(response, dict) and type(response.get("exit_code")) is int:
                event["shell_exit_code"] = response["exit_code"]
            if type(event.get("exit_code")) is int:
                event["shell_exit_code"] = event["exit_code"]
            tool_input = event.get("tool_input")
            if isinstance(tool_input, dict):
                event["tool_input"] = {
                    key: value[:1000] for key, value in tool_input.items()
                    if key in ("command", "description") and isinstance(value, str)
                }

        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(0.3)
            client.connect(SOCKET)
            client.settimeout(50 if permission else 1)
            client.sendall(json.dumps(event).encode())
            client.shutdown(socket.SHUT_WR)
            with client.makefile("rb") as stream:
                reply = stream.read(4096)
        if permission and reply:
            response = json.loads(reply)
            decision = response["hookSpecificOutput"]["decision"]["behavior"]
            if decision in ("allow", "deny"):
                output = {"behavior": decision}
                if decision == "deny":
                    output["message"] = "Пользователь отклонил запрос в Codex Friend."
                print(json.dumps({"hookSpecificOutput": {
                    "hookEventName": "PermissionRequest", "decision": output,
                }}))
    except (OSError, ValueError, AttributeError, KeyError, TypeError) as error:
        if demo:
            print(f"Codex Friend: {error}", file=sys.stderr)
            return 1
    return 0

if __name__ == "__main__":
    sys.exit(main())

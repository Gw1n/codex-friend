#!/bin/bash
# Собирает build/Codex Friend.app
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/Codex Friend.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/CodexFriend "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

# ./scripts/build.sh --install — положить в ~/Applications (нужно для автозапуска)
if [[ "${1:-}" == "--install" ]]; then
    pkill -x CodexFriend 2>/dev/null || true
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Codex Friend.app"
    cp -R "$APP" "$HOME/Applications/"
    open "$HOME/Applications/Codex Friend.app"
    echo "Установлено и запущено: ~/Applications/Codex Friend.app"
else
    echo "Готово: $APP"
    echo "Запуск: open \"$APP\"   (или ./scripts/build.sh --install)"
fi

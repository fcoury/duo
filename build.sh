#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="${DUO_OUTPUT:-build}"
app="$out/Dell Duo.app"
mkdir -p build "$app/Contents/MacOS" "$app/Contents/Resources"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/build/ModuleCache}"
xcrun clang -arch arm64 -mmacosx-version-min=13 -Wall -Wextra -Werror -O2 -c Sources/Link.c -o build/Link.o
core=(-target arm64-apple-macos13 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -import-objc-header Sources/Link.h
      Sources/Protocol.swift Sources/Monitor.swift Sources/Actions.swift Sources/Layout.swift
      Sources/MacScreens.swift Sources/MacWindows.swift Sources/DesktopMemory.swift build/Link.o -framework IOKit)
if [[ "${1:-}" == test ]]; then
    xcrun swiftc "${core[@]}" Tests/*.swift -o build/tests
    exec build/tests
fi
xcrun swiftc -O "${core[@]}" Sources/App.swift -framework Carbon -o "$app/Contents/MacOS/DellDuo"
cp Info.plist "$app/Contents"
cp hardware/m1ddc-LICENSE "$app/Contents/Resources"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "$out/Dell-Duo.zip"

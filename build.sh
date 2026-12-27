#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="${DUO_OUTPUT:-build}"
app="$out/Dell Duo.app"
mkdir -p build
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/build/ModuleCache}"
divider=(Sources/EventHooks.swift Sources/DividerGesture.swift Sources/HubMouse.swift Sources/PointerHold.swift Sources/DividerMonitor.swift
         Sources/DividerFeedback.swift Sources/PortalAudio.swift Sources/PortalView.swift)
if [[ "${1:-}" == test-panel ]]; then
    # Use the actual controls and AppKit window with no monitor driver linked.
    xcrun swiftc -D PANEL_TESTS -target arm64-apple-macos13 -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
        Sources/{App,Actions,Shortcuts,Protocol,LoginItem,DesktopMemory,Layout,MacScreens,MacWindows}.swift \
        "${divider[@]}" Tests/Panel/WindowTests.swift -o build/WindowTests
    exec build/WindowTests
fi
xcrun clang -arch arm64 -mmacosx-version-min=13 -Wall -Wextra -Werror -O2 -c Sources/Link.c -o build/Link.o
core=(-target arm64-apple-macos13 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -import-objc-header Sources/Link.h
      Sources/Protocol.swift Sources/Monitor.swift Sources/Actions.swift Sources/Shortcuts.swift Sources/Layout.swift
      Sources/MacScreens.swift Sources/MacWindows.swift Sources/DesktopMemory.swift Sources/LoginItem.swift
      Sources/DisplayWatcher.swift Sources/MacDisplayConnection.swift "${divider[@]}"
      build/Link.o -framework IOKit)
if [[ "${1:-}" == test ]]; then
    xcrun swiftc "${core[@]}" Tests/*.swift -o build/tests
    exec build/tests
fi
# Pin the certificate so adding another identity cannot change update signing.
identity="${DUO_SIGN_IDENTITY:-}"
if ! [[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]]; then
    echo "Set DUO_SIGN_IDENTITY to the 40-digit SHA-1 fingerprint from security find-identity -v -p codesigning." >&2
    exit 1
fi
identity=$(echo "$identity" | tr 'a-f' 'A-F')
identities=$(security find-identity -v -p codesigning)
if ! grep -Eq "^[[:space:]]*[0-9]+\) $identity \"(Developer ID Application|Apple Development): " <<< "$identities"; then
    echo "No valid Developer ID Application or Apple Development identity matches $identity." >&2
    exit 1
fi

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -O "${core[@]}" Sources/App.swift -framework Carbon -o "$app/Contents/MacOS/DellDuo"
cp Info.plist "$app/Contents"
cp hardware/m1ddc-LICENSE "$app/Contents/Resources"
mkdir -p "$app/Contents/Resources/Portal"
cp Assets/Portal/*.wav "$app/Contents/Resources/Portal/"
icons="$out/Duo.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
    sips -Z "$size" Assets/Duo.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    sips -Z "$((size * 2))" Assets/Duo.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/Duo.icns"
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "$out/Dell-Duo.zip"

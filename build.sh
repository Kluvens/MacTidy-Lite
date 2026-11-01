#!/bin/zsh
set -eu
cd "${0:A:h}"
app='轻理 Mac 简洁版.app'
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" /private/tmp/mactidy-simple-clang-cache
cp Info.plist "$app/Contents/Info.plist"
cp AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
xcrun swiftc -module-cache-path /private/tmp/mactidy-simple-clang-cache -O Main.swift -o "$app/Contents/MacOS/MacTidySimple" -framework SwiftUI -framework AppKit -parse-as-library
codesign --force --sign - "$app"

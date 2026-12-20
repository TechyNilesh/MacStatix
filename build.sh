#!/bin/zsh
# Builds MacStatix.app (Apple silicon and Intel) into ./build.
#   ./build.sh           build only
#   ./build.sh install   build, then copy the app to /Applications
#   ./build.sh dmg       build, then package dist/MacStatix-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")"

app="build/MacStatix.app"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

for arch in arm64 x86_64; do
    target="$arch-apple-macos13.0"
    xcrun --sdk macosx clang -O2 -target "$target" -c sensors.c -o "build/sensors-$arch.o"
    xcrun --sdk macosx swiftc -O -swift-version 5 -target "$target" -import-objc-header sensors.h \
        *.swift "build/sensors-$arch.o" -o "build/MacStatix-$arch"
done
lipo -create build/MacStatix-arm64 build/MacStatix-x86_64 -output "$app/Contents/MacOS/MacStatix"

cp Info.plist "$app/Contents/Info.plist"
cp AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
echo "Built $app"

case "${1:-}" in
install)
    pkill -x MacStatix 2>/dev/null || true
    rm -rf /Applications/MacStatix.app
    cp -R "$app" /Applications/MacStatix.app
    echo "Installed /Applications/MacStatix.app"
    ;;
dmg)
    version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
    staging="build/dmg"
    mkdir -p "$staging" dist
    cp -R "$app" "$staging/"
    ln -s /Applications "$staging/Applications"
    rm -f "dist/MacStatix-$version.dmg"
    hdiutil create -volname "MacStatix" -srcfolder "$staging" -ov -format UDZO \
        "dist/MacStatix-$version.dmg" >/dev/null
    echo "Packaged dist/MacStatix-$version.dmg"
    ;;
esac

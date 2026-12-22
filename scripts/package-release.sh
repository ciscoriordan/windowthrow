#!/bin/bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 'Developer ID Application: Company (TEAMID)' 'notary-profile'" >&2
    exit 64
fi
identity="$1"
notary_profile="$2"
if [[ "$identity" != "Developer ID Application: "* ]]; then
    echo "Use a Developer ID Application signing identity." >&2
    exit 64
fi

root="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
commit="$(git -C "$root" rev-parse HEAD)"
mkdir -p "$root/.build/releases"
release="$(mktemp -d "$root/.build/releases/${commit:0:12}.XXXXXX")"
mkdir "$release/source"
git -C "$root" archive "$commit" | tar -x -C "$release/source"

xcodebuild -project "$release/source/Mosaic.xcodeproj" -scheme WindowThrow \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$release/build" -quiet \
    ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY="$identity" OTHER_CODE_SIGN_FLAGS=--timestamp build

app="$release/build/Build/Products/Release/WindowThrow.app"
codesign --verify --deep --strict "$app"
architectures="$(lipo -archs "$app/Contents/MacOS/WindowThrow")"
if [[ " $architectures " != *" arm64 "* || " $architectures " != *" x86_64 "* ]]; then
    echo "Expected a universal build, found: $architectures" >&2
    exit 1
fi
entitlements="$(codesign -d --entitlements - "$app")"
if [[ "$entitlements" == *com.apple.security.get-task-allow* ]]; then
    echo 'Release build contains a debugger entitlement.' >&2
    exit 1
fi

version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
archive="$release/WindowThrow-$version.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
xcrun notarytool submit "$archive" --keychain-profile "$notary_profile" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --deep --strict "$app"
spctl --assess --type execute "$app"
rm "$archive"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
printf 'App: %s\nZIP: %s\n' "$app" "$archive"

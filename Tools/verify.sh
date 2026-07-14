#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
MODULES="$(mktemp -d /tmp/nagi-modules.XXXXXX)"
trap 'rm -rf "$MODULES"' EXIT
mkdir -p "$MODULES/ios" "$MODULES/watch"

cd "$ROOT"

swift test --package-path NagiCore -Xswiftc -warnings-as-errors

IOS_SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
WATCH_SDK="$(xcrun --sdk watchos --show-sdk-path)"

xcrun --sdk iphoneos swiftc \
  -parse-as-library -emit-module -module-name NagiCore \
  NagiCore/Sources/NagiCore/*.swift \
  -target arm64-apple-ios18.0 -sdk "$IOS_SDK" \
  -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -emit-module-path "$MODULES/ios/NagiCore.swiftmodule"

xcrun --sdk iphoneos swiftc \
  -parse-as-library -whole-module-optimization -emit-object \
  $(find NagiApp -name '*.swift' -print | sort) \
  -module-name Nagi \
  -target arm64-apple-ios18.0 -sdk "$IOS_SDK" \
  -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -I "$MODULES/ios" -o "$MODULES/NagiApp.o"

xcrun --sdk watchos swiftc \
  -parse-as-library -emit-module -module-name NagiCore \
  NagiCore/Sources/NagiCore/*.swift \
  -target arm64_32-apple-watchos11.0 -sdk "$WATCH_SDK" \
  -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -emit-module-path "$MODULES/watch/NagiCore.swiftmodule"

xcrun --sdk watchos swiftc \
  -parse-as-library -whole-module-optimization -emit-object \
  $(find NagiWatchApp -name '*.swift' -print | sort) \
  -module-name NagiWatchApp \
  -target arm64_32-apple-watchos11.0 -sdk "$WATCH_SDK" \
  -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -I "$MODULES/watch" -o "$MODULES/NagiWatchApp.o"

find NagiApp NagiWatchApp -path '*.lproj/*.strings' -print0 | xargs -0 -n1 plutil -lint
plutil -lint \
  NagiApp/Info.plist NagiWatchApp/Info.plist \
  NagiApp/Nagi.entitlements NagiApp/NagiDebug.entitlements NagiWatchApp/NagiWatch.entitlements \
  NagiApp/PrivacyInfo.xcprivacy NagiWatchApp/PrivacyInfo.xcprivacy

jq empty \
  NagiApp/Resources/Assets.xcassets/Contents.json \
  NagiApp/Resources/Assets.xcassets/AccentColor.colorset/Contents.json \
  NagiApp/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json \
  NagiWatchApp/Resources/Assets.xcassets/Contents.json \
  NagiWatchApp/Resources/Assets.xcassets/AccentColor.colorset/Contents.json \
  NagiWatchApp/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json

ruby Tools/verify_assets.rb
ruby Tools/verify_localizations.rb
xcrun swift-format lint --recursive NagiApp NagiWatchApp NagiCore

test "$(plutil -extract 'com\.apple\.developer\.healthkit' raw NagiApp/Nagi.entitlements)" = true
test "$(plutil -extract 'com\.apple\.developer\.healthkit\.background-delivery' raw NagiApp/Nagi.entitlements)" = true
test "$(plutil -extract 'com\.apple\.developer\.usernotifications\.time-sensitive' raw NagiApp/Nagi.entitlements)" = true
test "$(plutil -extract 'com\.apple\.developer\.healthkit' raw NagiWatchApp/NagiWatch.entitlements)" = true
test "$(plutil -extract WKBackgroundModes.0 raw NagiWatchApp/Info.plist)" = alarm
test "$(plutil -extract NSPrivacyAccessedAPITypes.0.NSPrivacyAccessedAPITypeReasons.0 raw NagiApp/PrivacyInfo.xcprivacy)" = CA92.1
test "$(plutil -extract NSPrivacyAccessedAPITypes.0.NSPrivacyAccessedAPITypeReasons.0 raw NagiWatchApp/PrivacyInfo.xcprivacy)" = CA92.1

echo "Nagi verification passed."

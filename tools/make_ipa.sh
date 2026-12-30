#!/bin/bash
# Собирает Klava.ipa без сертификата. Права записываются в подпись-заглушку, чтобы AltStore/Sideloadly перенесли общую папку (App Group).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcodebuild build -project Klava.xcodeproj -scheme Klava -configuration Release -sdk iphoneos -destination "generic/platform=iOS" -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO > build/xcode.log 2>&1 || { grep -nE "error|crash|Stack dump|Assertion|signal" build/xcode.log | cut -c1-600 | sort -u | head -40; echo "== конец журнала"; tail -80 build/xcode.log | cut -c1-600; exit 1; }
rm -rf build/Payload build/Klava.ipa; mkdir build/Payload
cp -R build/dd/Build/Products/Release-iphoneos/Klava.app build/Payload/
A=build/Payload/Klava.app
codesign -f -s - --entitlements Keyboard/Keyboard.entitlements "$A/PlugIns/KlavaKeyboard.appex"
codesign -f -s - --entitlements App/Klava.entitlements "$A"
codesign -d --entitlements - "$A/PlugIns/KlavaKeyboard.appex" 2>&1 | grep -q group.com.klava.keys
test -f "$A/PlugIns/KlavaKeyboard.appex/ru.klx" && test -f "$A/PlugIns/KlavaKeyboard.appex/ru.grams" && test -f "$A/PlugIns/KlavaKeyboard.appex/commas.bin" && test -f "$A/PlugIns/KlavaKeyboard.appex/tsya.bin" && test -f "$A/PlugIns/KlavaKeyboard.appex/slang.bin" && test -f "$A/PlugIns/KlavaKeyboard.appex/hints.txt" && test -f "$A/PlugIns/KlavaKeyboard.appex/emoji.bin"
(cd build && zip -qry Klava.ipa Payload)
ls -la build/Klava.ipa
unzip -l build/Klava.ipa | awk '{print $1, $4}' | grep -E "klx|ru.grams|commas|tsya|Info.plist|/Klava$|/KlavaKeyboard$|Assets.car"

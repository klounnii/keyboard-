#!/bin/bash
# Включает клавиатуру в симуляторе как настоящее расширение и гоняет сквозной тест.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p shots; export TEST_RUNNER_SHOTS="$PWD/shots"
id=$(xcrun simctl list devices available -j | python3 -c "import json,sys;d=json.load(sys.stdin)['devices'];print([x['udid'] for k in sorted(d) if 'iOS' in k for x in d[k] if x['name'].startswith('iPhone')][-1])")
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl boot "$id" & 
xcodebuild build-for-testing -project Klava.xcodeproj -scheme Live -destination "id=$id" -derivedDataPath build/dd CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES 2>&1 | grep -E "error:|\*\*"
wait; xcrun simctl bootstatus "$id" >/dev/null
xcrun simctl install "$id" build/dd/Build/Products/Debug-iphonesimulator/Klava.app
xcrun simctl spawn "$id" defaults write -g AppleKeyboards -array "ru_RU@sw=Russian;hw=Automatic" "en_US@sw=QWERTY;hw=Automatic"
xcrun simctl spawn "$id" defaults write -g AppleLanguages -array ru-RU
for k in DidShowContinuousPathIntroduction DidShowGestureKeyboardIntroduction; do xcrun simctl spawn "$id" defaults write com.apple.keyboard.preferences $k -bool true; xcrun simctl spawn "$id" defaults write com.apple.Preferences $k -bool true; done
xcrun simctl ui "$id" appearance dark
xcrun simctl shutdown "$id"; xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" >/dev/null
xcodebuild test-without-building -project Klava.xcodeproj -scheme Live -destination "id=$id" -derivedDataPath build/dd -parallel-testing-enabled NO 2>&1 | tee build/live.log | grep -E "error:|Test Case|Executed|LIVE|\*\*"; code=${PIPESTATUS[0]}
if [ $code != 0 ] && ! grep -q "LIVE «Клава» открыта" build/live.log; then
  echo "== второй заход: клавиатура включена через системные настройки напрямую"
  xcrun simctl spawn "$id" defaults write -g AppleKeyboards -array "ru_RU@sw=Russian;hw=Automatic" com.klava.keys.keyboard
  xcrun simctl shutdown "$id"; xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" >/dev/null
  TEST_RUNNER_DIRECT=1 xcodebuild test-without-building -project Klava.xcodeproj -scheme Live -destination "id=$id" -derivedDataPath build/dd -parallel-testing-enabled NO 2>&1 | tee build/live2.log | grep -E "error:|Test Case|LIVE|\*\*"; cat build/live2.log >> build/live.log
fi
sed -n '/TREE/,/ENDTREE/p' build/live.log | cut -c1-170 | head -900
echo "== расширение в системе"; xcrun simctl spawn "$id" launchctl list 2>/dev/null | grep -i klava; xcrun simctl spawn "$id" defaults read -g AppleKeyboards
xcrun simctl spawn "$id" log show --last 6m --style compact --predicate '(process CONTAINS "Klava" OR eventMessage CONTAINS "com.klava.keys.keyboard") AND (messageType == error OR messageType == fault OR eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "crash") AND NOT eventMessage CONTAINS "aptic"' 2>/dev/null | cut -c1-260 | head -40
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i klava; for f in ~/Library/Logs/DiagnosticReports/Klava*; do [ -f "$f" ] && head -c 6000 "$f"; done
exit $code

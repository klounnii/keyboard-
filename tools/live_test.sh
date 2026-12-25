#!/bin/bash
# Включает клавиатуру в симуляторе как настоящее расширение и гоняет сквозной тест.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p shots; export TEST_RUNNER_SHOTS="$PWD/shots" TEST_RUNNER_BARE="${BARE:+1}"
pick=$(bash tools/pick_iphone.sh); id=${pick%%|*}; echo "LIVE устройство: ${pick#*|}"
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl boot "$id" & 
xcodebuild build-for-testing -project Klava.xcodeproj -scheme Live -destination "id=$id" -derivedDataPath build/dd CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES ${BARE:+"SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG BARE"} 2>&1 | grep -E "error:|\*\*"
wait; xcrun simctl bootstatus "$id" >/dev/null
xcrun simctl install "$id" build/dd/Build/Products/Debug-iphonesimulator/Klava.app
xcrun simctl spawn "$id" defaults write -g AppleKeyboards -array "ru_RU@sw=Russian;hw=Automatic" "en_US@sw=QWERTY;hw=Automatic"
xcrun simctl spawn "$id" defaults write -g AppleLanguages -array ru-RU
for k in DidShowContinuousPathIntroduction DidShowGestureKeyboardIntroduction; do xcrun simctl spawn "$id" defaults write com.apple.keyboard.preferences $k -bool true; xcrun simctl spawn "$id" defaults write com.apple.Preferences $k -bool true; done
xcrun simctl ui "$id" appearance dark
xcrun simctl shutdown "$id"
# В симуляторе iOS 27 окно «Разрешить вставку?» не показывается: службе буфера не хватает права, и система молча отказывает.
# Поэтому только там отвечаем «разрешить» заранее. На iOS 26 тест, как человек, нажимает кнопку в самом окне.
if [[ "${pick#*|}" == *"iOS 27"* ]]; then
  db="$HOME/Library/Developer/CoreSimulator/Devices/$id/data/Library/TCC/TCC.db"
  sqlite3 "$db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version) VALUES ('kTCCServicePasteboard', 'com.klava.keys', 0, 2, 2, 1);" && echo "LIVE вставка разрешена заранее: $(sqlite3 "$db" "SELECT service, client, auth_value FROM access WHERE client LIKE 'com.klava%';" | tr '\n' ' ')"
fi
xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" >/dev/null
xcodebuild test-without-building -project Klava.xcodeproj -scheme Live -destination "id=$id" -derivedDataPath build/dd -parallel-testing-enabled NO -only-testing:KlavaUITests/LiveTests/${ONLY:-testRealKeyboard} 2>&1 | tee build/live.log | grep -E "error:|Test Case|Executed|LIVE|\*\*"; code=${PIPESTATUS[0]}
sed -n '/TREE/,/ENDTREE/p' build/live.log | cut -c1-170 | head -900
echo "== размещение"; xcrun simctl spawn "$id" log show --last 12m --style compact --predicate 'subsystem == "com.klava.probe"' 2>/dev/null | sed -nE 's/^[0-9-]+ ([0-9:.]+) .*KLAVA-PROBE/\1/; s/([0-9]+\.[0-9])[0-9]{2,}/\1/g; /вид|буфер|Notification/p' | cut -c1-1500 | head -${PROBE:-60}
echo "== буфер в системе"; xcrun simctl spawn "$id" log show --last 9m --info --debug --style compact --predicate 'process == "pasted" OR subsystem CONTAINS[c] "pasteboard" OR eventMessage CONTAINS[c] "pasteboard" OR eventMessage CONTAINS "kTCCServicePasteboard"' 2>/dev/null | grep -iE "klava|denied|deny|prompt|authori|not allowed|error|ask" | cut -c1-420 | tail -90
echo "== расширение в системе"; xcrun simctl spawn "$id" launchctl list 2>/dev/null | grep -i klava; xcrun simctl spawn "$id" defaults read -g AppleKeyboards
xcrun simctl spawn "$id" log show --last 6m --style compact --predicate '(process CONTAINS "Klava" OR eventMessage CONTAINS "com.klava.keys.keyboard") AND (messageType == error OR messageType == fault OR eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "crash") AND NOT eventMessage CONTAINS "aptic"' 2>/dev/null | cut -c1-260 | head -40
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i klava; for f in ~/Library/Logs/DiagnosticReports/Klava*; do [ -f "$f" ] && head -c 6000 "$f"; done
exit $code

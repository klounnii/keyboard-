#!/bin/bash
# Ставит приложение в симулятор, включает клавиатуру как расширение и снимает её рядом с родной.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p shots
id=$(xcrun simctl list devices available -j | python3 -c "import json,sys;d=json.load(sys.stdin)['devices'];print([x['udid'] for k in sorted(d) if 'iOS' in k for x in d[k] if x['name'].startswith('iPhone')][-1])")
xcodebuild build -project Klava.xcodeproj -scheme Klava -destination "id=$id" -derivedDataPath build/dd CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES 2>&1 | grep -E "error:|\*\*"
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
shot() { # имя, клавиатура, текст
  xcrun simctl boot "$id" 2>/dev/null; xcrun simctl bootstatus "$id" >/dev/null
  xcrun simctl spawn "$id" defaults write -g AppleKeyboards -array "$2"
  xcrun simctl spawn "$id" defaults write -g AppleLanguages -array ru-RU
  xcrun simctl spawn "$id" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  xcrun simctl shutdown "$id"; xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" >/dev/null
  xcrun simctl ui "$id" appearance dark
  xcrun simctl install "$id" build/dd/Build/Products/Debug-iphonesimulator/Klava.app
  xcrun simctl launch "$id" com.klava.keys -try "$3"; sleep 9
  xcrun simctl io "$id" screenshot "shots/live-$1.png"
}
shot apple "ru_RU@sw=Russian;hw=Automatic" ""
shot klava com.klava.keys.keyboard ""
xcrun simctl terminate "$id" com.klava.keys; xcrun simctl launch "$id" com.klava.keys -try "Ну прмвет"; sleep 5; xcrun simctl io "$id" screenshot shots/live-klava-fix.png
xcrun simctl spawn "$id" log show --last 2m --predicate 'process == "KlavaKeyboard"' --style compact 2>/dev/null | grep -iE "error|fault|crash" | head -10
true

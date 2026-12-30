#!/bin/bash
# Отправляет готовый IPA владельцу в Telegram: send_ipa.sh <файл> <версия>. Нужны TG_BOT_TOKEN и TG_CHAT_ID (секреты репозитория).
# Файл собирают несколько машин сразу, отправляет только та, чей файл появился первым (ARTIFACT_ID — её файл).
set -euo pipefail
f=$1; v=$2; api=${TG_API:-https://api.telegram.org}
if [ -z "${TG_BOT_TOKEN:-}" ] || [ -z "${TG_CHAT_ID:-}" ]; then echo "::notice::Секретов TG_BOT_TOKEN и TG_CHAT_ID нет, в Telegram не отправляем"; exit 0; fi
# Только личка: у групп и каналов номер отрицательный или с @.
[[ $TG_CHAT_ID =~ ^[0-9]+$ ]] || { echo "::error::TG_CHAT_ID должен быть номером человека, а не группы или канала"; exit 1; }
if [ -n "${ARTIFACT_ID:-}" ]; then
  first=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/artifacts?per_page=100" --jq '[.artifacts[].id]|min')
  [ "$first" = "$ARTIFACT_ID" ] || { echo "Файл уже отправила другая машина"; exit 0; }
fi
# Адрес с токеном отдаём через stdin, чтобы его не было в списке процессов.
r=$(printf 'url = "%s/bot%s/sendDocument"\n' "$api" "$TG_BOT_TOKEN" | curl -sS --config - --retry 3 --max-time 300 --form-string "chat_id=$TG_CHAT_ID" --form-string "caption=Клава $v" -F "document=@$f;filename=Klava-$v.ipa") || { echo "::error::Telegram не ответил"; exit 1; }
if grep -q '"ok": *true' <<<"$r"; then echo "Отправлено в Telegram"; else echo "::error::Telegram отказал: $(sed -n 's/.*"description": *"\([^"]*\)".*/\1/p' <<<"$r")"; exit 1; fi

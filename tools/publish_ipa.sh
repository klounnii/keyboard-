#!/bin/bash
# Выкладывает готовый IPA в релиз vВЕРСИЯ: publish_ipa.sh <файл> <версия>. Оттуда бот на сервере сам забирает новый файл и отправляет владельцу.
# Файл собирают несколько машин сразу, выкладывает только та, чей файл появился первым (ARTIFACT_ID — её файл).
set -euo pipefail
f=$1; v=$2
[[ $v =~ ^[0-9.]+$ ]] || { echo "::error::Не понял версию: $v"; exit 1; }
if [ -n "${ARTIFACT_ID:-}" ]; then
  first=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/artifacts?per_page=100" --jq '[.artifacts[].id]|min')
  [ "$first" = "$ARTIFACT_ID" ] || { echo "Файл уже выложила другая машина"; exit 0; }
fi
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT; cp "$f" "$d/Klava-$v.ipa"
gh release view "v$v" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1 ||
  gh release create "v$v" --repo "$GITHUB_REPOSITORY" --target "$GITHUB_SHA" --title "Клава $v" --notes "IPA без подписи: ставить через AltStore или Sideloadly." --latest
gh release upload "v$v" "$d/Klava-$v.ipa" --repo "$GITHUB_REPOSITORY" --clobber
echo "Выложено: Klava-$v.ipa"

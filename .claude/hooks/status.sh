#!/bin/bash
# Статус чата для виджета на iPhone и уведомление, когда работа закончена.
# Наружу уходит только состояние и ссылка на чат: ни названия, ни текста.
# Адрес берётся из переменной окружения KLOD_STATUS_TOPIC, в репозитории его нет: он открытый.
# Без переменной или вне облака скрипт молчит. Работе Claude он не мешает: всегда выходит с 0.
[ -n "$KLOD_STATUS_TOPIC" ] && [ -n "$CLAUDE_CODE_REMOTE_SESSION_ID" ] || exit 0

input=$(cat)
get() { jq -r "$1 // empty" <<<"$input" 2>/dev/null; }

id="session_${CLAUDE_CODE_REMOTE_SESSION_ID#*_}"
started="${TMPDIR:-/tmp}/klod-start-$id"
topic="$KLOD_STATUS_TOPIC"   # на этот адрес подписан телефон
priority=3
text=""

case "$1" in
  run)  # начал отвечать: видно в виджете, телефон не звенит
    title="Генерирует"; topic="$topic-run"; priority=1; text="Чат работает"
    [ "$2" = keep ] || date +%s > "$started" ;;
  done)
    title="Закончил"; text="Чат закончил работу"
    if [ -s "$started" ]; then
      s=$(( $(date +%s) - $(cat "$started") ))
      if [ "$s" -ge 60 ]; then text="$text за $((s / 60)) мин"; else text="$text за $s сек"; fi
    fi
    # продолжение того же ответа после проверки: второй раз не звеним
    [ "$(get .stop_hook_active)" = true ] && priority=1 ;;
  wait) title="Ждёт ответа"; text="Чату нужен ваш ответ"; priority=4 ;;
  fail)
    if [ "$(get .error)" = rate_limit ]; then
      title="Лимит"; priority=4
      reset=$(get .last_assistant_message | grep -oiE 'resets? [^.·|]{1,40}' | head -1)
      text="Лимит исчерпан${reset:+, $reset}"
    else
      title="Ошибка"; text="Чат остановился из-за ошибки"
    fi ;;
  *) exit 0 ;;
esac

jq -nc --arg topic "$topic" --arg title "$title" --arg message "$text" \
  --arg click "https://claude.ai/code/$id" --argjson priority "$priority" \
  '{topic: $topic, title: $title, message: $message, click: $click, priority: $priority}' |
  curl -sS -m 8 --retry 2 -o /dev/null -H 'Content-Type: application/json' --data-binary @- \
    "${KLOD_STATUS_URL:-https://ntfy.sh}" 2>/dev/null
exit 0

#!/bin/bash
# Статус чата для виджета на iPhone и уведомление, когда работа закончена.
# Наружу уходит только состояние, ссылка на чат и проценты лимитов: ни названия, ни текста.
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

send() {  # адрес, заголовок, текст, важность
  jq -nc --arg topic "$1" --arg title "$2" --arg message "$3" --argjson priority "$4" \
    --arg click "https://claude.ai/code/$id" \
    '{topic: $topic, title: $title, message: $message, click: $click, priority: $priority}' |
    curl -sS -m 8 --retry 2 -o /dev/null -H 'Content-Type: application/json' --data-binary @- \
      "${KLOD_STATUS_URL:-https://ntfy.sh}" 2>/dev/null
}
send "$topic" "$title" "$text" "$priority"

# Лимиты приходят только вместе с ответом модели, поэтому задаём самой лёгкой один вопрос в слово
# (около 1200 токенов), не чаще раза в 3 минуты на чат. Без настроек проекта, чтобы хуки не звали сами себя.
[ "$1" = wait ] && exit 0
asked="${TMPDIR:-/tmp}/klod-limits-$id"
[ -n "$(find "$asked" -mmin -3 2>/dev/null)" ] && exit 0
touch "$asked"
limits=$(cd "${TMPDIR:-/tmp}" && timeout 40 claude -p ok --model haiku --tools "" --system-prompt "Reply with: ok" \
    --strict-mcp-config --setting-sources "" --no-session-persistence --output-format stream-json --verbose </dev/null 2>/dev/null |
  jq -rs '[.[] | select(.type == "rate_limit_event") | .rate_limit_info.unifiedWindows // empty] | last // empty
    | [(.five_hour | select(.) | "5h \(.utilization * 100 | round) \(.resetsAt)"), (.seven_day | select(.) | "7d \(.utilization * 100 | round) \(.resetsAt)")] | join(" ")' 2>/dev/null)
if [ -n "$limits" ]; then send "$KLOD_STATUS_TOPIC-run" "Лимиты" "$limits" 1; else rm -f "$asked"; fi   # не вышло: спросит в следующий раз
exit 0

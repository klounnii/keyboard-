# Клава

Клавиатура для iPhone: вид как у родной, внутри умный ввод (раскладка, опечатки, слипшиеся слова, запятые, буква ё, имена, окончания, сокращения), переводчик Google, звуки и тренировка.

- `Core` — логика и тесты, работает и на Linux: `cd Core && swift test`
- `Shared`, `Keyboard`, `App` — вид, расширение клавиатуры, приложение
- `Resources` — словари, собираются `tools/count_corpus.py` и `tools/build_dict.py`
- `Resources/ru.grams` — какие слова идут друг за другом (пары и тройки из диалогов), обучается `tools/train_lm.cpp`. Собирается под конкретный `ru.klx`: пересобрал словарь — пересобери и модель
- `Resources/commas.bin` — модель запятых, обучается `tools/train_commas.cpp`; `Resources/tsya.bin` — «тся» или «ться», та же программа с `-DTSYA`
- `Resources/hints.txt` — какой эмодзи предлагать к слову: `tools/emoji_hints.py`, главный список в `tools/emoji_words.txt`
- `Resources/emoji.txt` — эмодзи в порядке родного меню и слова для поиска: `tools/emoji.py`, порядок снимает `tools/emoji_order.m` на macOS
- Качество меряет `klava-eval`: `cd Core && swift run -c release klava-eval ../Resources фразы.txt balance touch`
- IPA без подписи собирает GitHub Actions (`tools/make_ipa.sh`), ставить через AltStore или Sideloadly

Данные: wordfreq (CC BY-SA 4.0), OpenCorpora через pymorphy3 (CC BY-SA 3.0), ParaCrawl en-ru (CC0), Koziev/NLP_Datasets — диалоги (CC0), SCOWL, emojibase (MIT).

Готовый IPA сборка выкладывает в релизы (`tools/publish_ipa.sh`), оттуда бот на сервере сам забирает новый файл и отправляет владельцу в Telegram. Секреты не нужны.

## Статус чатов Claude

`.claude/hooks/status.sh` сообщает, что чат этого репозитория начал отвечать, закончил, ждёт ответа или упёрся в лимит, и сколько потрачено из 5-часового и недельного лимита (для этого спрашивает самую лёгкую модель одним словом, не чаще раза в 3 минуты). Виджет на iPhone это показывает, а приложение ntfy присылает уведомление. Нужны переменная окружения `KLOD_STATUS_TOPIC` в настройках облачного окружения и доступ к `ntfy.sh`; без них скрипт ничего не делает. Адрес в репозиторий не записывать: он открытый.

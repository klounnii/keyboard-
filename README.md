# Клава

Клавиатура для iPhone: вид как у родной, внутри умный ввод (раскладка, опечатки, слипшиеся слова, запятые, буква ё, имена, окончания, сокращения), переводчик Google, звуки и тренировка.

- `Core` — логика и тесты, работает и на Linux: `cd Core && swift test`
- `Shared`, `Keyboard`, `App` — вид, расширение клавиатуры, приложение
- `Resources` — словари, собираются `tools/count_corpus.py` и `tools/build_dict.py`
- `Resources/commas.bin` — модель запятых, обучается `tools/train_commas.cpp`; качество меряет `klava-eval`
- IPA без подписи собирает GitHub Actions (`tools/make_ipa.sh`), ставить через AltStore или Sideloadly

Данные: wordfreq (CC BY-SA 4.0), OpenCorpora через pymorphy3 (CC BY-SA 3.0), ParaCrawl en-ru (CC0), SCOWL.

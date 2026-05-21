# GameDevTitan

Глубокий тайкун-трибьют игровому сообществу. Godot 4.6.

**Статус:** Фаза 1 — ядро GameDevTitan по рубежам. Рубеж 1 закрыт (фокус-модель, эпохи, апгрейды, баланс), идёт рубеж 2 (разработчики-люди). Не релиз — внутренний прогресс.

## Источник истины

Дизайн, план, фазы — в vault MEDIATiger:
- `~/Vaults/MEDIATiger/GameDev/GAMEDEVTITAN-PLAYBOOK.md` — вся игра и весь план.
- `~/Vaults/MEDIATiger/GameDev/design/karta-mehanik.md` — карта механик.
- `~/Vaults/MEDIATiger/GameDev/studio/phase-0-kickoff.md` — бриф Фазы 0.
- `~/Vaults/MEDIATiger/GameDev/studio/phase-0-status.md` — текущий статус.

Правила репозитория — в [`CLAUDE.md`](./CLAUDE.md).

## Что в Фазе 0

Семь атомов слоя ядра, связанных в один играбельный цикл:

1. **Проект** — игрок выбирает жанр + тему + целевую консоль.
2. **Команда** — 1–2 сотрудника, распределение по стадиям (дизайн → код → арт → звук).
3. **Симуляция разработки** — прогресс во времени.
4. **Релиз** — выпуск на консоли.
5. **Оценка прессы** — числовой рейтинг.
6. **Доход** — продажи, зависящие от рейтинга.
7. **Найм / развитие** — потратить деньги → следующий проект.

Контент-заглушки: ~6–8 консолей, ~10 игр-жанров-тем, арт = прямоугольники.

## Как запускать

### С графикой

Открыть `project.godot` в Godot 4.6 → F5.

Godot можно скачать с [godotengine.org](https://godotengine.org/). На macOS — `/Applications/Godot.app`.

### Headless smoke-тест полного цикла

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --script res://sim/headless_run.gd
```

Прогон без графики проходит цикл «начать проект → выпустить → потратить доход → следующий» несколько раз подряд. Основа под авто-балансировку Фазы 1+.

## Технические рамки

- Только GDScript (не C#).
- Не распараллеливать загрузку ресурсов.
- Архитектура data-driven: контент в `data/*.json`, не в коде.
- Дисциплина узлов: пулинг, минимум сцен.

Полные правила — в `CLAUDE.md`.

## Структура

```
data/           # JSON-контент (консоли, жанры, темы)
scripts/core/   # autoload (GameState, ContentLoader, TimeManager)
scripts/managers/ # 7 атомов
scripts/models/   # модели (Project, Employee, ...)
scenes/         # .tscn сцены
sim/            # headless-режим
tests/          # smoke-тесты
```

---

*Гейм Прораб, MEDIATiger, 2026-05-21.*

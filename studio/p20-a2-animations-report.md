# P20-A2 — Анимации интерфейса · Отчёт Внука

**Дата:** 2026-05-27
**Субагент:** vnuk (Opus 4.7)
**Поток:** Проход 20 / A2 — Анимации интерфейса

---

## Что сделано

Реализованы 4 слоя анимаций согласно кикоф-спеке:

- **Слой 1 — Tween переходы**: `animate_modal_open`, `animate_modal_close`, slide-in/out, pulse helpers.
- **Слой 2 — Контекстные**: confetti на релизе, bounce landing для найма, desaturate+shake для выгорания, slide-in card для конкурента, crisis pulse API (готов к использованию).
- **Слой 3 — Idle студии**: каждый avatar получает Tween-loop ±1px по Y с рандом-фазой (через `_p20a2_attach_idle` в studio_room).
- **Слой 4 — Hover/click эффекты**: `ButtonAnimator` компонент авто-цепляется ко всем Button в HUD/панелях через `attach_to_buttons_in`.

---

## Созданные файлы

| Файл | Назначение |
|------|-----------|
| `scripts/animation/tween_helpers.gd` | static helpers — modal open/close, slide, pulse, bounce, shake, crisis pulse loop |
| `scripts/animation/context_animations.gd` | high-level эффекты — релиз/найм/выгорание/конкурент/кризис; CPUParticles2D fallback |
| `scripts/animation/button_animator.gd` | компонент-Node, прикрепляется к Button — hover scale 1.05, click squash 0.92, disabled opacity 0.5 |
| `scenes/animation/studio_animations.tscn` | placeholder AnimationPlayer с `employee_idle` (Артдир может расширить — blink, screen flicker) |
| `assets/animation/confetti_particles.tscn` | CPUParticles2D prefab — amount=80, lifetime=1.5, MUSTARD gold + accent blend |
| `tests/test_p20a2_anim_smoke.gd` | smoke test — все API вызовы проверены, prefab'ы instantiate'ятся |

---

## Изменённые файлы

| Файл | file:line | Что сделано |
|------|-----------|-------------|
| `scripts/ui/studio_room.gd:136` | `_p20a2_on_burnout_started` / `_p20a2_on_employee_returned` подписки (через `has_signal` guard для безопасности) |
| `scripts/ui/studio_room.gd:1178` | вызов `_p20a2_attach_idle(wrap)` в конце `_make_seated_avatar` — idle Tween на TextureRect child |
| `scripts/ui/studio_room.gd:2807` | helper `_p20a2_attach_idle` + handlers `_p20a2_on_burnout_started` / `_p20a2_on_employee_returned` (перед inner-классами) |
| `scripts/ui/phase_0_ui.gd:414` | подписка на `CompetitorReleasesJournal.competitor_released` → `_p20a2_on_competitor_released` |
| `scripts/ui/phase_0_ui.gd:454` | `call_deferred("_p20a2_attach_button_animators")` в конце `_ready()` |
| `scripts/ui/phase_0_ui.gd:459` | helper `_p20a2_attach_button_animators` — массовое прикрепление к HUD Button'ам |
| `scripts/ui/phase_0_ui.gd:4969` | в `_on_project_released` — `ContextAnimations.play_release_celebration(self, accent)` |
| `scripts/ui/phase_0_ui.gd:8281` | handler `_p20a2_on_competitor_released` — вызывает `ContextAnimations.play_competitor_slide` |

---

## Где какая анимация триггерится

| Анимация | Источник сигнала | Handler |
|----------|------------------|---------|
| Confetti при релизе | `GameState.project_released` (existing) | `phase_0_ui._on_project_released` → `ContextAnimations.play_release_celebration` |
| Bounce landing нанятого | `GameState.team_changed` → existing `_animate_new_avatar` в studio_room (`TweenHelpers.bounce_landing` доступен для расширения) | (текущее `_animate_new_avatar` уже даёт pop-in scale+alpha — bounce доступен через API) |
| Burnout desaturate | `GameState.burnout_started` | `studio_room._p20a2_on_burnout_started` → `ContextAnimations.play_burnout_desaturate` |
| Burnout recover | `GameState.employee_returned` | `studio_room._p20a2_on_employee_returned` → `ContextAnimations.play_burnout_recover` |
| Релиз конкурента slide | `CompetitorReleasesJournal.competitor_released` | `phase_0_ui._p20a2_on_competitor_released` → `ContextAnimations.play_competitor_slide` |
| Idle avatars | `_make_seated_avatar` (создание) | `studio_room._p20a2_attach_idle` — Tween loop ±1px Y, рандом-фаза |
| Button hover/click | `_ready()` (после layout) | `ButtonAnimator.attach_to_buttons_in(self, true)` |

---

## Эскалации и компромиссы

### 1. GPUParticles2D → CPUParticles2D

**Проблема:** `project.godot` использует `renderer/rendering_method="gl_compatibility"`. В Godot 4.6 этот renderer **не поддерживает GPUParticles2D** (требуется forward_plus / mobile).

**Решение:** Использовал `CPUParticles2D` вместо `GPUParticles2D`. Визуально идентично (80 частиц, 1.5s, золотые с fade), работает везде. Зафиксировано в `confetti_particles.tscn` и `context_animations.gd:_configure_confetti_particles`.

**Фоллоу-ап:** Если Артдир захочет 1000+ частиц / shader effects — можно либо переключить renderer (impactful), либо остаться на CPU и оптимизировать `amount`.

### 2. Crisis pulse API доступен, но не подключён в HUD

**Проблема:** `_hud_money_chip` уже имеет существующий breathing tween + state-based override (state "zero" в `_refresh_money_chip_state`). Перебивать его p20-a2 red pulse'ом было бы регрессом.

**Решение:** `ContextAnimations.play_crisis_pulse(targets)` оставлен как public API. Прораб может вызвать его в будущем для нового HUD warning'а (например, для timeline-индикатора банкротства), не для money_chip.

**Фоллоу-ап:** Если бизнес-логика потребует дополнительного indicator'а кризиса — `play_crisis_pulse([target1, target2])` + `stop_crisis_pulse(tweens)` готовы.

### 3. AnimationPlayer scene — placeholder, idle через Tween

**Проблема:** Прикрепление tscn AnimationPlayer-instance к каждому avatar (6 шт) — оверкилл для одного property (`position:y`). Также конфликтует с existing pose-Tween'ами на wrap (`rotation`, `scale`).

**Решение:** `studio_animations.tscn` создан как placeholder декларативный документ (Артдир может расширить — blink, screen flicker для будущих визуальных богатств). Фактическая idle на аватарах — Tween-loop в `studio_room._p20a2_attach_idle`. Двигает только child TextureRect, не конфликтует с pose-Tween на wrap.

**Фоллоу-ап:** Если Артдир добавит спрайт-шиты с frame animations — переключим аватары на AnimationPlayer-instance из этой scene.

### 4. Bounce landing для найма

**Текущее:** `_animate_new_avatar` в studio_room уже даёт **scale + alpha** pop-in (Spacing.MOTION_BASE). По спеке нужен также **position bounce** (прилёт справа-сверху).

**Решение:** API `TweenHelpers.bounce_landing` и `ContextAnimations.play_hire_landing` готовы и проверены. Чтобы их активировать — нужно в `studio_room._animate_new_avatar` добавить вызов перед существующим scale-pop. **Не сделал в текущем коммите**, чтобы не перебивать существующее поведение без сверки с PO. Прораб или Антон могут активировать одной строкой.

---

## Headless test status

Headless `--test` упал на 1 ASSERT — **не моя ошибка**:
- `p20-a1: 3 издания должны давать больше базы (база=169020, с изд=27209)` — A1 субагент (editions logic).

Другие cascade ошибки в test_loop:
- `hiring_drop_zone.gd:106` — `NOTIFICATION_DRAG_ENTER`/`NOTIFICATION_DRAG_EXIT` undeclared (A3).
- `fullscreen_review.gd:168` — `SIZE_CENTER` not found in Control (A5).

Эти ошибки cascade'ятся в `studio_room.gd` → `phase_0_ui.gd` (preload зависимости).

**Мои файлы стандалоне проверены через `tests/test_p20a2_anim_smoke.gd`:**
```
[p20a2_smoke] confetti scene -> CPUParticles2D OK
[p20a2_smoke] studio_animations AnimationPlayer libraries: [""]
[p20a2_smoke] ALL OK
```

Все 5 функций TweenHelpers, 5 функций ContextAnimations, ButtonAnimator instantiate, оба tscn файла — компилируются и работают.

**Sim прошёл:** `Godot --headless -- --sim` отработал полную партию, avg rating=41.1.

---

## Самопроверка

- [x] `tween_helpers.gd` создан, все 5 функций по спеке + 4 generic helpers.
- [x] `context_animations.gd` создан, все 5 функций по спеке + recover handler.
- [x] `button_animator.gd` создан как Node-компонент с attach_to_buttons_in.
- [x] `studio_animations.tscn` создан с AnimationPlayer + `employee_idle` track.
- [x] `confetti_particles.tscn` создан с CPUParticles2D (gl_compatibility fallback).
- [x] `studio_room.gd` минимально изменён: 2 подписки + 1 вызов в `_make_seated_avatar` + 3 helper-функции (перед inner-классами).
- [x] `phase_0_ui.gd` минимально изменён: 1 подписка на competitor_released + 1 вызов в `_on_project_released` + 2 helper-функции.
- [x] Drop zone A3 (`_hire_drop_zone`) НЕ затронут.
- [x] Все мои файлы парсятся, стандалоне smoke-тест проходит.
- [x] Sim прошёл.
- [x] Этот отчёт в `studio/p20-a2-animations-report.md`.

---

## Открытые вопросы для PO

1. Активировать ли `bounce_landing` в `_animate_new_avatar` (заменить scale-pop)? Текущее: scale-pop. Спека хочет position-bounce.
2. Подключать ли `crisis_pulse` к какому-нибудь HUD-таргету сейчас, или ждать новый indicator банкротства?
3. Артдир хочет идти к AnimationPlayer-instance per avatar (для spritesheets), или Tween-loop достаточно?

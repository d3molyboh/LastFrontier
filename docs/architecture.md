# LF-01 · устройство кода

Документ фиксирует границы модулей. Правила боя описаны в `Last_Frontier_Plan_v2.md` (разделы 1–3, 6 и строки арбалета в разделе 4).

## Папки

| Папка | Содержимое |
|---|---|
| `data/balance.json` | Все числа баланса, карта и волны. Единственный источник чисел. |
| `sim/` | Правила боя. Только `RefCounted`, без узлов сцены, `Input` и `Time`. |
| `save/` | Профиль и запись на диск. |
| `game/` | Сцена, ввод, интерфейс. Читает состояние `sim/`, вызывает команды, правил не дублирует. |
| `tests/` | Проверки без графики. |

Скрипты подключают друг друга через `preload`, а не через `class_name`: так проект запускается без кэша импорта. GDScript с явными типами.

## Координаты

Единица длины — клетка. Центр клетки (x, y) — это `Vector2(x, y)`. Изометрия существует только в `game/`.

- Поле 13 × 9. Дорога (0,2) → (10,2) → (10,6) → (2,6), длина 22. Ворота — клетка (2,6).
- Короткий проход (4,3), (4,4), (4,5): строить нельзя, ходить можно.
- Стены (0,4), (1,4), (2,4), (2,5), (2,7), (2,8): строить и ходить нельзя. Двор за воротами: x 0–1, y 5–8. Страж попадает туда через ворота.
- Страж ходит по клеткам кратчайшим путём (`AStarGrid2D`, диагональ только без среза углов), башни ему не мешают.

## `sim/battle_sim.gd`

Шаг фиксированный: `BattleSim.DT = 1/30` с. Сцена накапливает время и вызывает `step()` нужное число раз. Случайности нет.

Создание: `BattleSim.new(balance, hero_level, attempt_id)`.

Состояние (сцена только читает): `phase` (`"ready"` до первой волны, `"wave"`, `"prep"`, `"finished"`), `paused`, `time`, `gold`, `gate_hp`, `gate_max_hp`, `wave_index` (с 0, до первой волны −1), `prep_left`, `mission_xp`, `kills`, `hero`, `enemies`, `towers`, `map`, `outcome` (`{}` до конца боя).

- `hero`: `pos`, `hp`, `max_hp`, `alive`, `path`, `moving`, `held_ids`, `attack_cd`.
- Враг: `id`, `type`, `hp`, `max_hp`, `dist` (пройдено по дороге), `pos`, `held`, `attack_cd`.
- Башня: `id`, `cell`, `level` (1–2), `cooldown`. Связь: `sim.link_target_id` (приказ, −1 если нет) и `sim.link_active`.

Команды возвращают `{"ok": bool, "reason": String}`. При отказе состояние не меняется.

`start_wave()`, `set_paused(bool)`, `move_hero(cell)`, `can_build(cell)`, `build(cell)`, `can_upgrade(tower_id)`, `upgrade(tower_id)`, `link(tower_id)`, `unlink()`.

Причины отказа: `road`, `wall`, `gate`, `shortcut`, `occupied`, `out_of_bounds`, `no_gold`, `max_level`, `no_tower`, `hero_dead`, `unreachable`, `finished`, `not_ready`, `already_linked`. Недостающую сумму команды постройки и улучшения кладут в `"missing"`.

События для показа копятся в массиве, сцена забирает их через `drain_events()`: `spawn`, `shot` (`tower_id`, `from`, `to`, `target_ids`, `pierce`), `enemy_hit`, `enemy_killed`, `breach`, `gate_hit`, `hero_hit`, `hero_attack`, `hero_died`, `link_on`, `link_off`, `wave_started`, `wave_cleared`, `finished`.

## Порядок шага

1. На паузе и после конца боя шаг ничего не делает.
2. Таймеры волны и появление врагов.
3. Движение стража, затем удержание. Идущий страж никого не держит. Стоящий держит до двух врагов в радиусе ближнего боя: уже удержанных сохраняет, новых берёт ближайших к воротам.
4. Движение неудержанных врагов. Дошедший до ворот уходит с поля и ставит в очередь урон воротам.
5. Удары стража, врагов и выстрелы башен ставят урон в очередь по состоянию до урона. Никто не умирает посреди шага.
6. `resolve_damage(queue)` применяет всю очередь. Затем один раз фиксируются гибели: золото, XP миссии, смерть стража, освобождение врагов, обрыв связи. Результат не зависит от порядка очереди.
7. Исход: `outcome.gd`. Поражение проверяется раньше победы.
8. Конец волны и переход к подготовке.

Элемент очереди: `{"target": "enemy" | "hero" | "gate", "id": int, "amount": float, "physical": bool}`.

## Башни · `sim/tower_system.gd`

Башня бьёт мгновенно по врагу с наименьшим остатком пути в радиусе. Связь активна, пока жив страж и он в радиусе связи от башни `link_target_id`. `link` ведёт стража к ближайшей для него клетке в этом радиусе, а если он уже внутри, включается сразу. Приказ идти в клетку вне радиуса сбрасывает связь сразу. Со связью болт задевает ещё одного врага: ближайшего к башне среди стоящих на линии выстрела (отрезок длиной в дальность башни, полуширина из баланса), с полным уроном. Одна цель получает один болт один раз.

## Исход и профиль

`sim/outcome.gd`, статические функции:

- `evaluate(gate_hp, hero_alive, spawns_left, enemies_left) -> String`: `""`, `"victory"` или `"defeat"`.
- `awarded_xp(result, hero_alive, mission_xp) -> int`.
- `zero_reason(result, hero_alive) -> String`: `""`, `"defeat"`, `"hero_dead"`.

`sim/progression.gd`: `xp_to_next(balance, level)`, `apply_xp(balance, level, xp, gained) -> {"level", "xp"}`, `hero_max_hp(balance, level)`.

`BattleSim.outcome`: `attempt_id`, `result`, `hero_alive`, `mission_xp`, `awarded_xp`, `zero_reason`, `gate_hp`, `duration`, `kills`.

`save/profile_store.gd`: `ProfileStore.new(path, balance)`, `load_profile()`, `new_attempt_id()`, `commit(outcome) -> Dictionary`. `commit` пишет прогресс и результат вместе (временный файл, затем переименование) и возвращает запись для экрана итогов: поля `outcome` плюс `level_before`, `xp_before`, `level_after`, `xp_after`. Повторный `commit` с тем же `attempt_id` возвращает сохранённую запись и ничего не меняет. `last_result` хранит последнюю запись.

## Сцена · `game/`

`main.gd` создаёт `ProfileStore` и `BattleSim`, накапливает время, вызывает `step()`, раздаёт события и при `phase == "finished"` один раз вызывает `store.commit(sim.outcome)`, после чего показывает итоги. Перед `add_child` тест может задать `main.profile_path`; из командной строки путь задаёт `-- --profile=<файл>`. Обычный путь — `user://profile.json`.

| Файл | Ответственность |
|---|---|
| `main.gd`, `main.tscn` | Сборка сцены, цикл, `restart()` |
| `iso.gd` | Перевод клеток в экран и обратно |
| `field_view.gd` | Земля, дорога, стены, ворота, подсветка |
| `units_view.gd` | Страж, враги, башни, полосы здоровья, выстрелы, связь |
| `hud.gd` | Верхняя панель, волна, предупреждения, старт волны |
| `ui_theme.gd` | Цвета, размеры, стили кнопок и панелей |
| `battle_input.gd` | Касания и мышь: приказы и режим постройки (01.7) |
| `tower_panel.gd` | Карточки постройки и башни (01.7) |
| `pause_menu.gd` | Пауза (01.7) |
| `results_panel.gd` | Итоги (01.8), `show_record(record)`, сигнал `replay_requested` |

Интерфейс живёт в `CanvasLayer` и учитывает безопасные отступы через `ui_theme.gd`.

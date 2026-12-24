# Глава «Врата пограничья» · контракт модулей (LF-02, LF-03)

Дополняет `architecture.md`; при расхождении верен этот файл. Общие правила (фиксированный шаг, очередь урона, `preload`, явные типы, числа только в `data/balance.json`) прежние. Поведение миссии `gates` не меняется.

## Данные · `data/balance.json`

- `missions[id]`: `gates`, `bridges_north`, `bridges_south`, `siege`. Поля: `node`, `name`, `start_gold`, `gate_hp`, `prep_time`, `towers` (доступные типы), `max_level`, `abilities`, `goal` (`null`, `{"type": "gate_hp", "min", "text"}` или `{"type": "no_tower_lost", "text"}`), `map`, `waves`.
- `map`: `roads` — массив дорог (линий), каждая заканчивается в `gate`; `lane_names`; `walls`; `water` (нельзя строить и ходить, мост — клетка дороги поверх реки); `shortcut`; `yard` `[x, y, w, h]` только для показа; `hero_start`; `width`, `height`.
- Волна: прежний вид `{pattern, repeats, interval, group_interval}` (линия 0, начало 0) или `{"groups": [{lane, at, pattern, repeats, interval, group_interval}]}`.
- `towers[type]`: `levels` (I–IV, индекс 0–3), `branches` (два варианта V уровня), плюс особенности семейства. `enemies`, `abilities`, `items`, `chapter`.

## Симуляция

`BattleSim.new(balance, hero_level, attempt_id, mission_id := "gates", items := [])`. Новые поля: `mission_id`, `mission` (словарь из баланса), `items`, `stats`, `zones`, `abilities`, `towers_lost`.

`stats` считается один раз из `balance.hero` и предметов: `speed`, `damage`, `attack_interval`, `melee_radius`, `max_held`, `link_radius`, `damage_taken` (множитель, 1.0), `linked_rate` (множитель, 1.0). Множители предметов перемножаются, `link_radius_add` складывается. Весь код берёт эти значения из `stats`.

### Карта и линии

`BattleMap`: `roads` (массив массивов точек), `lane_count()`, `lane_length(lane)`, `pos_at(dist, lane := 0)`, `cell_class` добавляет `"water"`; `yard: Rect2i`, `lane_names`. `road_points` и `road_length` остаются как данные линии 0.

У врага есть `lane` и `dist` по своей линии. Все сравнения «ближе к воротам» идут по остатку `lane_length - dist`. `spawn_enemy(type, dist := 0.0, lane := 0)`; событие `spawn` несёт `lane`.

`lane_warnings() -> Array[Dictionary]`: `{"lane", "in" (секунд до первого врага), "types" (без повторов)}`. В `ready` и `prep` — линии следующей волны (`in` = остаток подготовки + время первого появления; в `ready` остаток 0). В `wave` — линии, на которых ближайшее появление наступит не позже `warn_time`, если на этой линии сейчас нет живых врагов.

### Башни

Поля: `type`, `level` (1–5), `branch` (`""` до V), `hp`, `max_hp`. Команды: `can_build(cell, type := "crossbow")`, `build(cell, type := "crossbow")`, `can_upgrade(id, branch := "")`, `upgrade(id, branch := "")`. Новые причины отказа: `no_type`, `water`, `choose_branch` (IV→V без ветки или с неизвестной), `max_level` (также предел миссии). `tower_stats(tower) -> Dictionary` — строка баланса текущего уровня; `next_cost(tower) -> int` (−1, если предел). Улучшение прибавляет к `hp` разницу максимумов.

- Арбалет: как в `architecture.md`. `burst`: `bolts` болтов с паузой `bolt_gap`, затем перезарядка `1/rate`, отсчитанная от первого болта; цель прежняя, а если она погибла или ушла — новая. `split`: `targets` разных целей (ближайшие к воротам), каждая получает один болт. Со связью каждый болт пробивает ещё одного врага; за один залп один враг получает не больше одного болта.
- Баллиста: броня умножается на `armor_factor`, со связью на `linked_armor_factor`.
- Катапульта: урон всем врагам в `radius` от позиции цели; со связью поражённые замедлены (`slow_factor` на `slow_time`). `tar`: дополнительно зона огня `sim.zones` `{id, pos, radius, left, tick_left, dps, tower_id}`, раз в `burn_tick` урон `dps * burn_tick` без учёта брони. Зоны живут и после гибели башни.
- У связанной башни темп умножается на `stats.linked_rate`.

Башня с `hp <= 0` исчезает в общей фиксации гибелей: событие `tower_destroyed` (`tower_id`, `cell`, `tower_type`), обрыв связи, `towers_lost += 1`, клетка свободна. Событие `tower_hit` (`tower_id`, `amount`, `hp`).

Событие `shot`: `tower_id`, `tower_type`, `branch`, `from`, `to`, `target_ids`, `pierce`, `linked`, для катапульты `radius`. Событие `zone_added`.

Элемент очереди: `target` бывает `"tower"`; у врагов необязательный `armor_factor` (по умолчанию 1) и `slow` (`{"factor", "time"}`).

### Поведение врагов

`enemy.mode`: `"road"`, `"hunt"`, `"attack_tower"`, `"taunt"`, `"return"`; `path`, `target_tower_id`, `taunt_left`, `slow_left`, `slow_factor`, `phase` (1 или 2). Удержание стражем важнее любого режима, кроме `unstoppable`. Скорость везде умножается на замедление.

- **Сапёр** (`hunt_range` в данных): на дороге ищет ближайшую по длине пути башню не дальше `hunt_range`, идёт к ней по клеткам (река и стены непроходимы, башни не мешают), встаёт в 1 клетке и бьёт `tower_dps` раз в `attack_interval`. Башня пропала — ищет следующую в том же радиусе, иначе возвращается (`return`) к ближайшей точке своей линии и продолжает путь оттуда. Для выбора цели башнями его `dist` в это время равен `dist` ближайшей точки линии.
- **Таран** (`unstoppable`): не удерживается, на «Вызов» не отвечает, стража не бьёт. Дойдя до конца дороги, остаётся там и раз в `gate_interval` бьёт ворота на `gate_damage` (первый удар сразу), пока жив. При `hp <= at * max_hp` один раз переходит в фазу 2: новые `armor` и `speed`, событие `ram_phase`.

### Способности

`use_ability(name) -> {ok, reason}`; `abilities[name] = {"left": float, "cooldown": float}`. Имена: `taunt`, `shield` (если `mission.abilities`), `smoke` (если есть предмет с `"ability": "smoke"`, в любой миссии). Причины: `hero_dead`, `cooldown`, `finished`, `not_available`, `no_target` (для `taunt`: восстановление не тратится). Отсчёт идёт только пока идёт бой (не на паузе); восстановление считается с момента применения. Событие `ability` (`name`).

- `taunt`: до `targets` ближайших неудержанных врагов без `unstoppable` в `radius` на `duration` идут к стражу и бьют его с расстояния `melee_radius` в счёт обычного урона, даже если он уже держит двоих. Потом возвращаются на дорогу, сапёр снова ищет башню.
- `shield`: урон стражу умножается на `damage_factor`.
- `smoke`: страж не получает урона, никого не держит, связь не действует (приказ связи сохраняется и возвращается после дыма), вызванные враги сразу возвращаются.

Предмет с `shot`: страж сам стреляет в ближайшего к себе врага (физический урон), на ходу тоже, но не в дыму; событие `hero_shot` (`from`, `to`, `target_id`).

### Исход

`outcome` дополняется: `mission_id`, `node`, `items`, `towers_lost`, `goal_met` (bool, только при победе; без цели `false`), `gate_max_hp`.

## Профиль v2 · `save/profile_store.gd`

Файл: прежние поля с `version: 2` и `chapter`:
`{"route": "" | "north" | "south", "completed": {node: {"gate_hp", "gate_max_hp", "hero_alive", "goal_met", "mission_id"}}, "items": [id], "rewarded": [node], "pending": {} | {"node", "options": [id]}}`.

Профиль v1 читается и переводится: уровень, опыт, `last_result`, `applied_attempts` сохраняются; `mission_1_completed = true` даёт пройденный узел `gates` (`gate_hp` из `last_result`, если там победа, иначе 0) и ожидающий выбор из двух предметов. Поле `mission_1_completed` остаётся в файле и в API.

- `commit(outcome)`: победа записывает узел (при повторе хранится лучший `gate_hp`); первый раз для узла из `reward_nodes` создаёт `pending`: 2 разных предмета, 3 при `goal_met`, из ещё не полученных. Набор детерминирован по `attempt_id` и пишется вместе с прогрессом одной записью. Запись результата получает `"offer"`: список предметов или `[]`.
- `choose_item(id) -> {ok, reason}` (`no_pending`, `not_offered`, `save_failed`): предмет в `items`, узел в `rewarded`, `pending` очищен.
- `choose_route(route) -> {ok, reason}` (`unknown`, `locked`, `save_failed`): доступно после `gates` без `pending`; менять можно, пока `bridges` не пройден.
- `node_state(node) -> String`: `"locked"`, `"open"`, `"completed"`. Узел открыт, если предыдущий пройден и нет `pending`; для `bridges` нужен и выбранный маршрут (до выбора `"choose_route"`).
- `mission_for(node) -> String`, `chapter_finished() -> bool`, `reset_chapter() -> bool`: очищает `chapter`, уровень и опыт остаются.

## Экраны

`game/app.tscn` (`app.gd`) — главная сцена: карта главы ↔ бой. С `--demo=` сразу запускает `main.tscn`, как раньше. `main.gd` по-прежнему запускается отдельно (тесты); до `add_child` можно задать `mission_id`, `items`, `profile_path`, `store`. Сигнал `exit_requested` ведёт на карту.

| Файл | Ответственность |
|---|---|
| `chapter_map.gd` | Узлы главы, выбор берега с ценой, предметы, уровень, «Начать главу заново» |
| `item_choice.gd` | Выбор предмета после победы (и при входе, если `pending` не пуст) |
| `chapter_final.gd` | Финал: маршрут, предметы, уровень, состояние ворот по миссиям |
| `hero_bar.gd` | Портреты героев и их способности с восстановлением |

## Герои (до трёх на поле)

`balance.heroes[type]`: `guardian`, `archer`, `engineer`; `missions[id].heroes` — кто выходит в этой миссии, первый всегда `guardian`. `balance.hero` остаётся данными стража и общих правил (`regen_delay`).

- `sim.heroes: Array[Hero]`, `sim.hero` = `heroes[0]` (страж). У героя: `id` (индекс), `type`, `stats` (как `sim.stats`, свои), прежние поля. `sim.stats` = `hero.stats`. Предметы действуют только на стража. Уровень общий: каждый герой получает `hp_per_level` и `regen_per_level`.
- `move_hero(cell, hero_id := 0)`. Герои не мешают друг другу проходить. `enemy.held_by` — id героя, −1 если свободен; `held` означает `held_by >= 0`. Удержание: герои по порядку id берут ближайших к воротам в своём радиусе до своего `max_held`; удержанный бьёт того, кто держит.
- Связь с башней — только у стража. Вызванные враги идут к стражу.
- **Стрелок**: стоя и не в рукопашной стреляет в ближайшего к воротам врага в `shot.range`. `volley`: урон всем врагам в `radius` вокруг цели с наибольшим числом соседей в пределах `range`; `no_target`, если стрелять не в кого.
- **Инженер**: стоя и никого не держа, чинит одну повреждённую башню (с наименьшей долей HP) в `repair.radius` на `repair.rate` HP/с. `repair`: сразу `amount` HP всем повреждённым башням в `radius`; `no_target`, если чинить нечего.
- Способности: `sim.abilities[name]` дополнительно хранит `hero` (id). Недоступны после гибели своего героя; дым, щит и вызов — стража.
- Правило гибели прежнее и касается только стража: победа с погибшим стражем даёт 0 XP. Гибель стрелка или инженера лишает их только до конца боя. `outcome.fallen` — массив типов погибших героев. Поражение как раньше только по воротам.
- События `hero_hit`, `hero_attack`, `hero_died`, `hero_shot`, `ability` несут `hero_id`; новое `tower_repaired` (`tower_id`, `amount`) для разового ремонта. `tower.repairing: bool` для показа постоянного.

Экран: `hero_bar.gd` — слева внизу строка на героя: портрет-кнопка (HP, выбор, гибель, угроза) и его способности. Приказы идут выбранному герою (`main.ui_state.selected_hero_id`); тап по герою на поле тоже выбирает его. Заменяет `ability_bar.gd`.

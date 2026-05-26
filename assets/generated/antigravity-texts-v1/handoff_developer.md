# GameDevTitan — Инструкция по интеграции текстового контента v1
**Дата:** 26 мая 2026 г.  
**Для разработчиков (Godot / GDScript)**  
**Статус:** 100% готовность, базы скомпилированы и валидированы.

Этот документ описывает структуру текстового контент-пака из **1900 элементов** и содержит практическое руководство по его подключению в Godot.

---

## 📂 1. Состав файлов и директории

Все файлы расположены в директории:  
`assets/generated/antigravity-texts-v1/`

### Файловая структура:
*   **`index.json`** — Мастер-каталог с версией и описанием эпох.
*   **`events.json`** — **600** случайных событий и уведомлений (выставки, технологии, быт студии).
*   **`competitor_releases.json`** — **300** пародийных игр-конкурентов с ретро-описаниями.
*   **`critic_reviews.json`** — **400** подробных рецензий от 15 архетипов игровых критиков.
*   **`team_replies.json`** — **200** фраз сотрудников студии (floating speech bubbles) на 10 триггеров.
*   **`media_events.json`** — **250** внешних культурных явлений (кино, музыка, события) с жанровыми множителями.
*   **`trends.json`** — **150** хронологических трендов популярности жанров по десятилетиям.

---

## 🏛️ 2. Хронологический словарь и атмосфера эпох

Особая гордость контент-пака — **исторически достоверная терминология** для ранних эпох (Эра 1 «Заря» и Эра 2 «8-бит»), отражающая дух времени в СССР и мире:

| Понятие / Эра | Эра 1 и 2 (1970-1980-е гг.) | Эра 3, 4 и далее (с 1990-х гг.) |
| :--- | :--- | :--- |
| **Gameplay** | *игровой процесс*, *игровой цикл* | *геймплей*, *геймплейный* |
| **Content** | *игровое содержание*, *разнообразие* | *контент*, *объем контента* |
| **Project** | *разработка*, *игра*, *труд*, *продукт* | *проект*, *тайтл* |
| **Industry** | *мир электронных игр*, *сфера досуга* | *индустрия*, *рынок*, *бизнес* |
| **Interface** | *оформление экрана*, *управление* | *интерфейс*, *UI* |
| **Developers** | *авторы*, *создатели*, *программисты* | *разработчики*, *девелоперы* |
| **Trends** | *оригинальные идеи*, *веяния* | *тренды*, *тенденции* |

Благодаря этому разграничению игра звучит потрясающе аутентично: отзывы критиков из 1978 года пишутся благородным техническим языком, а в 2010-х годах сменяются профессиональным индустриальным сленгом.

---

## 🛠️ 3. Руководство по интеграции в GDScript (Godot)

Для удобной загрузки текстовых баз в Godot рекомендуется написать глобальный синглтон (Autoload) `ContentLoader`.

### Пример реализации синглтона `ContentLoader.gd`:
```gdscript
# ==============================================================================
# GameDevTitan — Автозагрузчик текстовых ресурсов
# ==============================================================================
extends Node

const BASE_PATH = "res://assets/generated/antigravity-texts-v1/"

var events: Array = []
var competitor_releases: Array = []
var critic_reviews: Array = []
var team_replies: Array = []
var media_events: Array = []
var trends: Array = []

func _ready() -> void:
	events = _load_json_file(BASE_PATH + "events.json")
	competitor_releases = _load_json_file(BASE_PATH + "competitor_releases.json")
	critic_reviews = _load_json_file(BASE_PATH + "critic_reviews.json")
	team_replies = _load_json_file(BASE_PATH + "team_replies.json")
	media_events = _load_json_file(BASE_PATH + "media_events.json")
	trends = _load_json_file(BASE_PATH + "trends.json")
	print("[ContentLoader] Загружено текстовых элементов: ", 
		events.size() + competitor_releases.size() + critic_reviews.size() + 
		team_replies.size() + media_events.size() + trends.size()
	)

func _load_json_file(path: String) -> Array:
	if not FileAccess.file_exists(path):
		printerr("[ContentLoader] Файл не найден: ", path)
		return []
	
	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	file.close()
	
	var json = JSON.new()
	var error = json.parse(content)
	if error == OK:
		if typeof(json.data) == TYPE_ARRAY:
			return json.data
		else:
			printerr("[ContentLoader] Ошибка: Ожидался массив в ", path)
	else:
		printerr("[ContentLoader] Ошибка парсинга JSON в ", path, " строка: ", json.get_error_line(), " ошибка: ", json.get_error_message())
	return []

# ==============================================================================
# Функции выборки
# ==============================================================================

# Получить случайную фразу сотрудника по роли и триггеру (например, crunch_start, salary_paid)
func get_random_team_reply(archetype: String, trigger_name: String) -> String:
	var pool = []
	for item in team_replies:
		if item.get("archetype") == archetype and item.get("trigger") == trigger_name:
			pool.append(item.get("text"))
	
	if pool.size() > 0:
		return pool[randi() % pool.size()]
	return "Работаем..."

# Получить отзывы критиков для игры на основе жанра, эпохи и диапазона оценок
func get_critic_reviews(genre: String, era: String, final_score: int, count: int = 4) -> Array:
	var bucket = "51-70"
	if final_score <= 30: bucket = "1-30"
	elif final_score <= 50: bucket = "31-50"
	elif final_score <= 70: bucket = "51-70"
	elif final_score <= 85: bucket = "71-85"
	else: bucket = "86-100"
	
	var pool = []
	for item in critic_reviews:
		if item.get("era_trigger") == era and item.get("score_bucket") == bucket:
			# Совпадение по жанровому триггеру или общие отзывы
			if item.get("genre_trigger") == "any" or item.get("genre_trigger") == genre:
				pool.append(item)
				
	pool.shuffle()
	return pool.slice(0, count)
```

---

## 💬 4. Динамические подстановки в событиях
Игровые события в `events.json` содержат плейсхолдеры в фигурных скобках (например, `{title}`, `{cost}`, `{employee}`). Их можно легко заменять в GDScript:

```gdscript
# Пример форматирования текста события
func format_event_text(raw_text: String, placeholders: Dictionary) -> String:
	var formatted = raw_text
	for key in placeholders.keys():
		formatted = formatted.replace("{" + key + "}", str(placeholders[key]))
	return formatted
```

Все базы данных полностью готовы, лишены дубликатов ID и проверены на отсутствие синтаксических ошибок JSON. Удачной разработки!

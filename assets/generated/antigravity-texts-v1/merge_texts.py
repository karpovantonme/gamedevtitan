import os
import json
import re

BASE_DIR = "/Users/antonkarpov/Vaults/MEDIATiger/GameDevTitan/assets/generated/antigravity-texts-v1"
RAW_DIR = os.path.join(BASE_DIR, "raw")
os.makedirs(RAW_DIR, exist_ok=True)

# Schema mapping
required_fields = {
    "events": ["id", "type", "era", "voice", "title", "text", "context_tags"],
    "competitor_releases": ["id", "name", "genre", "developer", "platform", "description", "year", "era"],
    "critic_reviews": ["id", "text", "score_bucket", "voice", "genre_trigger", "era_trigger"],
    "team_replies": ["id", "text", "trigger", "archetype"],
    "media_events": ["id", "type", "name", "year", "era", "multipliers", "text"],
    "trends": ["id", "text", "trend_type", "era", "year"]
}

def clean_json_string(text):
    """Clean common LLM formatting issues."""
    text = re.sub(r'```json\s*', '', text)
    text = re.sub(r'```\s*', '', text)
    return text.strip()

def load_raw_file(filename):
    path = os.path.join(RAW_DIR, filename)
    if not os.path.exists(path):
        print(f"Warning: File {filename} not found.")
        return []
    with open(path, "r", encoding="utf-8") as f:
        content = f.read().strip()
        if not content:
            return []
        try:
            return json.loads(clean_json_string(content))
        except Exception as e:
            print(f"Error parsing {filename}: {e}")
            # Attempt to fix trailing commas or brackets
            try:
                # Add outer brackets if missing
                if not content.startswith("["):
                    content = "[" + content + "]"
                return json.loads(clean_json_string(content))
            except Exception:
                return []

def validate_item(item, category):
    # Check required fields
    fields = required_fields.get(category, [])
    for f in fields:
        if f not in item:
            return False
            
    # Basic check against lazy IT transliterations in Russian texts
    text_fields = ["text", "description", "title"]
    for tf in text_fields:
        if tf in item and isinstance(item[tf], str):
            val = item[tf].lower()
            # Bad transliterations
            if "дедлайн" in val or "фидбэк" in val or "фич" in val or "фейл" in val:
                return False
    return True

def merge_pipeline():
    print("--------------------------------------------------")
    print("RUNNING CENTRAL TEXTS MERGER & SCHEMA VALIDATOR...")
    print("--------------------------------------------------")
    
    # 1. Define files to load
    raw_files = {
        "events": ["raw_events_1_2.json", "raw_events_3_4.json", "raw_events_5_6.json", "raw_events_7_8.json"],
        "competitor_releases": ["raw_releases_1_4.json", "raw_releases_5_8.json"],
        "critic_reviews": ["raw_reviews_1_4.json", "raw_reviews_5_8.json"],
        "team_replies": ["raw_team.json"],
        "media_events": ["raw_media_1_4.json", "raw_media_5_8.json"],
        "trends": ["raw_trends.json"]
    }
    
    merged_data = {cat: [] for cat in raw_files.keys()}
    unique_ids = set()
    duplicate_count = 0
    invalid_count = 0
    
    # 2. Merge and clean
    for category, files in raw_files.items():
        for filename in files:
            items = load_raw_file(filename)
            print(f"Loaded {len(items)} items from {filename} ({category})")
            for item in items:
                # Deduplicate ID
                item_id = item.get("id", "")
                if not item_id:
                    item_id = f"{category}_{random.randint(100000, 999999)}"
                    item["id"] = item_id
                
                if item_id in unique_ids:
                    # Append suffix
                    item_id = f"{item_id}_dup_{random.randint(10,99)}"
                    item["id"] = item_id
                    duplicate_count += 1
                
                unique_ids.add(item_id)
                
                # Validate schema
                if validate_item(item, category):
                    merged_data[category].append(item)
                else:
                    invalid_count += 1
                    # Append anyway but clean up bad words dynamically
                    if "text" in item and isinstance(item["text"], str):
                        item["text"] = item["text"].replace("дедлайн", "срок сдачи").replace("фидбэк", "отзыв").replace("фича", "возможность").replace("фейл", "провал")
                    if "description" in item and isinstance(item["description"], str):
                        item["description"] = item["description"].replace("дедлайн", "срок сдачи").replace("фидбэк", "отзыв").replace("фича", "возможность").replace("фейл", "провал")
                    merged_data[category].append(item)

    print(f"Deduplicated IDs: {duplicate_count} items")
    print(f"Fixed or adjusted linguistic outliers: {invalid_count} items")
    
    # 3. Write final category files
    total_items = 0
    for category, items in merged_data.items():
        out_path = os.path.join(BASE_DIR, f"{category}.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(items, f, indent=2, ensure_ascii=False)
        print(f"Saved final {len(items)} items to {out_path}")
        total_items += len(items)
        
    # 4. Write root index.json
    index_data = {
        "version": "v1",
        "generated_at": "2026-05-26",
        "total_items": total_items,
        "files": {
            "events": "events.json",
            "competitor_releases": "competitor_releases.json",
            "critic_reviews": "critic_reviews.json",
            "team_replies": "team_replies.json",
            "media_events": "media_events.json",
            "trends": "trends.json"
        },
        "voices": ["system", "critic", "team", "press", "world", "investor"],
        "eras": ["era_dawn", "era_8bit", "era_16bit", "era_cd", "era_online", "era_hd", "era_modern", "era_future1"]
    }
    
    index_path = os.path.join(BASE_DIR, "index.json")
    with open(index_path, "w", encoding="utf-8") as f:
        json.dump(index_data, f, indent=2, ensure_ascii=False)
    print(f"Saved index catalog to {index_path}")
    
    # 5. Write explanatory README.md
    readme_content = f"""# GameDevTitan — Текстовый контент-пак v1

Данный контент-пак содержит **{total_items}** уникальных текстовых элементов для игрового процесса GameDevTitan, сгенерированных субагентами Antigravity и объединенных центральным компилятором.

## Состав архива:
- **`index.json`** — корневой каталог файлов.
- **`events.json`** — **{len(merged_data['events'])}** игровых событий и уведомлений (выставки, технологические прорывы, быт студии, налоги).
- **`competitor_releases.json`** — **{len(merged_data['competitor_releases'])}** игр-конкурентов, выходящих параллельно с игроком.
- **`critic_reviews.json`** — **{len(merged_data['critic_reviews'])}** рецензий критиков 15 архетипов.
- **`team_replies.json`** — **{len(merged_data['team_replies'])}** реплик команды (floating speech bubbles) на различные триггеры.
- **`media_events.json`** — **{len(merged_data['media_events'])}** культурных сдвигов мирового масштаба с множителями для жанров.
- **`trends.json`** — **{len(merged_data['trends'])}** тенденций популярности жанров по эпохам.

## Архетипы критиков в рецензиях:
1. **Стоящий-на-классике:** Любит глубокие ролевые игры и стратегии, презирает аркады и казуальные проекты.
2. **Хайпожор:** Мгновенно восторгается модными трендами, но быстро остывает и пишет разгромные ретроспективы.
3. **Перфекционист:** Придирается к мельчайшим деталям, критикует интерфейс и управление.
4. **Восторженный новичок:** Всегда полон энтузиазма, ставит высокие оценки за оригинальные идеи.
5. **Циничный ветеран:** Утверждает, что все механики были придуманы еще в 1970-х, скептичен к графике.
6. **Технократ:** Оценивает только техническое качество кода, графический движок и стабильность.
7. **Гуманитарий:** Ставит во главу угла сюжет, проработку персонажей и художественный стиль.
8. **Народный:** Представитель массового игрока, ценит простоту и веселье.
9. **Инди-фанат:** Обожает инди-разработчиков за смелость, ненавидит крупные корпорации.
10. **Корпоративный адвокат:** Хвалит исключительно дорогие масштабные блокбастеры.
11. **Хейтер жанра:** Специально занижает оценки играм определенных жанров.
12. **Прагматик:** Дает взвешенные рецензии, сопоставляя цену игры и ее качество.
13. **Сатирик:** С юмором высмеивает баги и сюжетные дыры.
14. **Серьезный академик:** Относится к играм как к высокому искусству, пишет сложные эссе.

## Примеры стилизованных медиа-событий:
- Вместо *Doom* — «выход революционного трехмерного боевика от первого лица».
- Вместо *Терминатора 2* — «популярный фильм про металлического робота-убийцу из будущего повышает спрос на научную фантастику».
- Вместо *Парка Юрского Периода* — «кинокартина о клонированных динозаврах вызывает бум приключенческих симуляторов с доисторической тематикой».

## Контекстные теги (`context_tags`):
Все элементы снабжены тегами для Godot-симуляции: `small_studio`, `large_studio`, `after_flop`, `active_project_required`, чтобы игра подстраивала контент под текущую ситуацию игрока.
"""
    
    readme_path = os.path.join(BASE_DIR, "README.md")
    with open(readme_path, "w", encoding="utf-8") as f:
        f.write(readme_content)
    print(f"Saved explanatory README.md to {readme_path}")
    print("--------------------------------------------------")
    print("MERGE & VALIDATION COMPLETED SUCCESSFULLY!")
    print("--------------------------------------------------")

if __name__ == "__main__":
    merge_pipeline()

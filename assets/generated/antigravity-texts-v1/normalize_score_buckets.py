#!/usr/bin/env python3
"""
normalize_score_buckets.py
Нормализует поле score_bucket в critic_reviews.json: словесные значения → числовые.

Маппинг (по PO-вердикту):
  low    → 1-30
  medium → 51-70
  good   → 71-85
  high   → 86-100

31-50 (числовое) — остаётся как есть.

Запуск: python3 normalize_score_buckets.py
In-place правка critic_reviews.json рядом с этим скриптом.
"""

import json
import os
import sys

MAPPING = {
    "low": "1-30",
    "medium": "51-70",
    "good": "71-85",
    "high": "86-100",
}

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
INPUT_PATH = os.path.join(SCRIPT_DIR, "critic_reviews.json")


def normalize(path: str) -> None:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)

    if not isinstance(data, list):
        print(f"ERROR: expected array at root, got {type(data)}", file=sys.stderr)
        sys.exit(1)

    stats = {k: 0 for k in MAPPING}
    unknown = []

    for item in data:
        bucket = item.get("score_bucket", "")
        if bucket in MAPPING:
            stats[bucket] += 1
            item["score_bucket"] = MAPPING[bucket]
        elif bucket not in ("1-30", "31-50", "51-70", "71-85", "86-100"):
            unknown.append((item.get("id", "?"), bucket))

    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")

    print(f"Нормализовано записей:")
    for word, count in stats.items():
        if count:
            print(f"  {word!r} → {MAPPING[word]!r}: {count}")
    if unknown:
        print(f"WARN: неизвестные значения bucket (не тронуты):")
        for id_, bucket in unknown:
            print(f"  id={id_!r} bucket={bucket!r}")
    else:
        print("Неизвестных значений нет.")

    # Validate JSON после записи
    with open(path, "r", encoding="utf-8") as f:
        json.load(f)
    print(f"JSON валиден. Файл обновлён: {path}")


if __name__ == "__main__":
    normalize(INPUT_PATH)

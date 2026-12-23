# -*- coding: utf-8 -*-
"""
Дампер всех предметов, русских названий и иконок из клиента HiTechClassic 1.7.10
для веб-админки LOLY SHOP.

Запуск:
    python dump_items.py
    или просто двойной клик по run_dump.bat

Результат:
    catalog.json  — база предметов для web/index.html
    icons/        — извлечённые пиксельные PNG-иконки по модам
"""

import json
import os
import re
import shutil
import sys
import zipfile
from pathlib import Path

CLIENT_DIR = Path(r"D:\mcskill\clients\HiTech_Classic_1.7.10")
OUT_DIR = Path(__file__).resolve().parent
ICONS_DIR = OUT_DIR / "icons"
CATALOG_PATH = OUT_DIR / "catalog.json"

SKIP_JARS = {
    "forge.jar",
    "liteloader.jar",
    "fonts.jar",
    "lwjgl3ify",
    "unimixins",
    "angelica",
    "gtnhlib",
    "hodgepodge",
    "coretweaks",
    "DiscordRPC",
    "journeymap",
    "Python.jar",
    "ClassicShell",
    "GeckoLib",
    "BetterQuesting",
    "CustomNPCs",
    "DwCity",
    "MSCore",
}

MOD_NICE_NAMES = {
    "minecraft": "Minecraft",
    "draconicevolution": "Draconic Evolution",
    "ic2": "Industrial Craft 2",
    "appliedenergistics2": "Applied Energistics 2",
    "thermalexpansion": "Thermal Expansion",
    "thermalfoundation": "Thermal Foundation",
    "thermaldynamics": "Thermal Dynamics",
    "advancedsolarpanel": "Advanced Solar Panels",
    "gravisuite": "GraviSuite",
    "extrautilities": "Extra Utilities",
    "extracells": "ExtraCells 2",
    "enderio": "Ender IO",
    "bigreactors": "Big Reactors",
    "opencomputers": "OpenComputers",
    "openblocks": "OpenBlocks",
    "forestry": "Forestry",
    "avaritia": "Avaritia",
    "minefactoryreloaded": "MineFactory Reloaded",
    "projectred": "ProjectRed",
    "powerutils": "PowerUtils",
    "chisel": "Chisel",
    "ironchest": "Iron Chests",
    "solarflux": "Solar Flux",
    "strangermind": "StrangerMind",
    "mcs_addons": "McSkill Addons",
    "dwcity": "DwCity",
}


def should_skip_jar(name: str) -> bool:
    low = name.lower()
    for token in SKIP_JARS:
        if token.lower() in low:
            return True
    return False


def parse_lang_bytes(data: bytes) -> dict:
    result = {}
    text = data.decode("utf-8", errors="ignore")
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k = k.strip()
        v = v.strip()
        if k.endswith(".name") and v:
            # Убираем цветовые коды Minecraft (§a, §f и т.д.)
            v = re.sub(r"§.", "", v).strip()
            if v:
                result[k] = v
    return result


def clean_id_part(name: str) -> str:
    return re.sub(r"\.png$", "", name, flags=re.IGNORECASE).strip()


def nice_fallback_name(raw_name: str) -> str:
    s = raw_name.replace("_", " ").replace(".", " ")
    s = re.sub(r"([a-z])([A-Z])", r"\1 \2", s)
    return " ".join(w.capitalize() for w in s.split())


def scan_archive(jar_path: Path, lang_ru: dict, lang_en: dict, icons_map: dict, items_by_key: dict, extract_icons: bool):
    try:
        with zipfile.ZipFile(jar_path, "r") as zf:
            names = zf.namelist()

            # 1. Локализация (ru_RU + en_US)
            for n in names:
                nl = n.lower()
                if nl.startswith("assets/") and nl.endswith("/lang/ru_ru.lang"):
                    lang_ru.update(parse_lang_bytes(zf.read(n)))
                elif nl.startswith("assets/") and nl.endswith("/lang/en_us.lang"):
                    lang_en.update(parse_lang_bytes(zf.read(n)))

            # 2. Текстуры предметов и блоков
            for n in names:
                m = re.match(r"^assets/([^/]+)/textures/(items|blocks)/(.+\.png)$", n, flags=re.IGNORECASE)
                if not m:
                    continue
                modid = m.group(1).lower()
                kind = m.group(2).lower()
                rel_png = m.group(3)
                # Пропускаем служебные/анимированные дубли
                if "/" in rel_png and kind == "blocks":
                    continue
                stem = clean_id_part(rel_png.replace("/", "_"))
                if not stem or stem.endswith("_overlay") or stem.startswith("destroy_stage"):
                    continue

                rel_out = f"icons/{modid}/{kind}/{rel_png}".replace("\\", "/")
                if extract_icons:
                    out_file = OUT_DIR / rel_out
                    if not out_file.exists():
                        out_file.parent.mkdir(parents=True, exist_ok=True)
                        with zf.open(n) as src, open(out_file, "wb") as dst:
                            shutil.copyfileobj(src, dst)

                # Сохраняем иконку по ключу (item важнее block при совпадении имени)
                key = f"{modid}:{stem.lower()}"
                if key not in icons_map or kind == "items":
                    icons_map[key] = rel_out

                items_by_key.setdefault(key, {
                    "mod": modid,
                    "rawName": stem,
                    "kind": "item" if kind == "items" else "block",
                    "icon": rel_out,
                })
    except Exception as e:
        print(f"  [!] Пропущен {jar_path.name}: {e}")


def parse_minetweaker_log(log_path: Path) -> list:
    """Извлекает реальные ID предметов формата <mod:item:dmg> из minetweaker.log."""
    found = {}
    if not log_path.exists():
        return []
    pattern = re.compile(r"<([A-Za-z0-9_.\-]+):([A-Za-z0-9_.\-]+)(?::(\d+))?>")
    text = log_path.read_text(encoding="utf-8", errors="ignore")
    for m in pattern.finditer(text):
        mod, item, dmg_s = m.group(1), m.group(2), m.group(3)
        if mod.lower() in {"ore", "liquid", "gas"}:
            continue
        dmg = int(dmg_s) if dmg_s and dmg_s.isdigit() else 0
        key = (mod, item, dmg)
        found[key] = {"mod": mod, "item": item, "dmg": dmg}
    return list(found.values())


def lookup_display_name(modid: str, raw_name: str, lang_ru: dict, lang_en: dict) -> str:
    low_mod = modid.lower()
    low_name = raw_name.lower()
    candidates = [
        f"item.{raw_name}.name",
        f"tile.{raw_name}.name",
        f"item.{low_mod}.{raw_name}.name",
        f"tile.{low_mod}.{raw_name}.name",
        f"item.{low_mod}:{raw_name}.name",
        f"tile.{low_mod}:{raw_name}.name",
        f"item.{low_name}.name",
        f"tile.{low_name}.name",
    ]
    for c in candidates:
        if c in lang_ru:
            return lang_ru[c]
    for c in candidates:
        if c in lang_en:
            return lang_en[c]

    # Частичный поиск без учёта регистра
    suffix = f".{low_name}.name"
    for k, v in lang_ru.items():
        if k.lower().endswith(suffix):
            return v
    for k, v in lang_en.items():
        if k.lower().endswith(suffix):
            return v

    return nice_fallback_name(raw_name)


def main():
    if not CLIENT_DIR.exists():
        print(f"Ошибка: папка клиента не найдена: {CLIENT_DIR}")
        input("Нажми Enter для выхода...")
        sys.exit(1)

    print("=== LOLY SHOP Catalog Dumper ===")
    print(f"Клиент: {CLIENT_DIR}")
    print(f"Вывод:  {OUT_DIR}")
    print()

    lang_ru = {}
    lang_en = {}
    icons_map = {}
    items_by_key = {}

    archives = []
    mc_jar = CLIENT_DIR / "minecraft.jar"
    if mc_jar.exists():
        archives.append(mc_jar)

    mods_dir = CLIENT_DIR / "mods"
    if mods_dir.exists():
        for p in sorted(mods_dir.glob("*.jar")):
            if not should_skip_jar(p.name):
                archives.append(p)

    print(f"Найдено архивов для сканирования: {len(archives)}")
    for idx, jar in enumerate(archives, 1):
        print(f"  [{idx}/{len(archives)}] {jar.name}")
        scan_archive(jar, lang_ru, lang_en, icons_map, items_by_key, extract_icons=True)

    print()
    print(f"Русских переводов: {len(lang_ru)} | Английских: {len(lang_en)} | Иконок: {len(icons_map)}")

    # Собираем итоговый список: приоритет реальным ID из minetweaker.log + все найденные предметы с иконками
    catalog = []
    seen = set()

    mt_items = parse_minetweaker_log(CLIENT_DIR / "minetweaker.log")
    print(f"Реальных ID из minetweaker.log: {len(mt_items)}")

    for entry in mt_items:
        mod = entry["mod"]
        item = entry["item"]
        dmg = entry["dmg"]
        full_id = f"{mod}:{item}"
        dedup = (full_id, dmg)
        if dedup in seen:
            continue
        seen.add(dedup)

        icon_key = f"{mod.lower()}:{item.lower()}"
        icon_path = icons_map.get(icon_key)
        if not icon_path:
            # Пробуем убрать префиксы item. / tile.
            clean = re.sub(r"^(item|tile)\.", "", item.lower())
            icon_path = icons_map.get(f"{mod.lower()}:{clean}", "")

        catalog.append({
            "id": full_id,
            "dmg": dmg,
            "displayName": lookup_display_name(mod, re.sub(r"^(item|tile)\.", "", item), lang_ru, lang_en),
            "mod": mod.lower(),
            "modName": MOD_NICE_NAMES.get(mod.lower(), mod),
            "icon": icon_path,
            "source": "minetweaker",
        })

    # Добавляем остальные предметы по текстурам и модам
    for key, info in sorted(items_by_key.items()):
        mod = info["mod"]
        raw = info["rawName"]
        full_id = f"{mod}:{raw}"
        dedup = (full_id, 0)
        if dedup in seen:
            continue
        seen.add(dedup)
        catalog.append({
            "id": full_id,
            "dmg": 0,
            "displayName": lookup_display_name(mod, raw, lang_ru, lang_en),
            "mod": mod,
            "modName": MOD_NICE_NAMES.get(mod, mod),
            "icon": info["icon"],
            "source": "texture",
        })

    payload = {
        "generatedAt": __import__("datetime").datetime.now().strftime("%Y-%m-%d %H:%M"),
        "total": len(catalog),
        "items": catalog,
    }

    with open(CATALOG_PATH, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))

    print()
    print(f"ГОТОВО! Сохранено предметов в catalog.json: {len(catalog)}")
    print(f"Иконки лежат в: {ICONS_DIR}")
    print("Теперь можешь открыть web/index.html или залить папку web/ на GitHub Pages.")


if __name__ == "__main__":
    main()

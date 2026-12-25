# -*- coding: utf-8 -*-
"""
Дампер предметов, русских названий и иконок из клиента HiTechClassic 1.7.10
для веб-админки LOLY SHOP & AE2 HYPERION.

Поддерживает:
  1. NEI CSV дампы (dumps/item.csv / dumps/itempanel_csv.csv) — 100% точные ID из игры!
  2. Реальные ID из home/shopItems.txt, home/hyperion_ac.dat, home/currencies.txt
  3. minetweaker.log и scripts/*.zs (если не пустые)
  4. Все моды (включая CustomNPCs, DwCity, MSCore) и вложенные папки текстур (items/ и blocks/)

Запуск:
    python dump_items.py
    или двойной клик по run_dump.bat
"""

import csv
import json
import re
import shutil
import sys
import zipfile
from pathlib import Path

CLIENT_DIR = Path(r"D:\mcskill\clients\HiTech_Classic_1.7.10")
OUT_DIR = Path(__file__).resolve().parent
HOME_DIR = OUT_DIR.parent / "home"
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
    "customnpcs": "CustomNPCs",
    "mscore": "MSCore",
}


def should_skip_jar(name: str) -> bool:
    low = name.lower()
    for token in SKIP_JARS:
        if token.lower() in low:
            return True
    return False


def norm_key(s: str) -> str:
    """Нормализация имени для нечёткого подбора иконок."""
    s = s.lower()
    s = re.sub(r"^(item|tile)\.", "", s)
    s = re.sub(r"^(item|block|part|ingot|dust|plate|wire|cell|upgrade)", "", s)
    s = re.sub(r"[^a-z0-9]", "", s)
    return s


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


def scan_archive(jar_path: Path, lang_ru: dict, lang_en: dict, icons_map: dict, icons_fuzzy: dict, items_by_key: dict, extract_icons: bool):
    try:
        with zipfile.ZipFile(jar_path, "r") as zf:
            names = zf.namelist()

            for n in names:
                nl = n.lower()
                if nl.startswith("assets/") and nl.endswith("/lang/ru_ru.lang"):
                    lang_ru.update(parse_lang_bytes(zf.read(n)))
                elif nl.startswith("assets/") and nl.endswith("/lang/en_us.lang"):
                    lang_en.update(parse_lang_bytes(zf.read(n)))

            for n in names:
                m = re.match(r"^assets/([^/]+)/textures/(items|blocks)/(.+\.png)$", n, flags=re.IGNORECASE)
                if not m:
                    continue
                modid = m.group(1).lower()
                kind = m.group(2).lower()
                rel_png = m.group(3)
                # Пропускаем только служебные стадии разрушения/оверлеи
                base_name = rel_png.rsplit("/", 1)[-1]
                stem = clean_id_part(base_name)
                if not stem or stem.endswith("_overlay") or stem.startswith("destroy_stage"):
                    continue

                rel_out = f"icons/{modid}/{kind}/{rel_png}".replace("\\", "/")
                if extract_icons:
                    out_file = OUT_DIR / rel_out
                    if not out_file.exists():
                        out_file.parent.mkdir(parents=True, exist_ok=True)
                        with zf.open(n) as src, open(out_file, "wb") as dst:
                            shutil.copyfileobj(src, dst)

                full_stem = clean_id_part(rel_png.replace("/", "_")).lower()
                for cand in (stem.lower(), full_stem):
                    key = f"{modid}:{cand}"
                    if key not in icons_map or kind == "items":
                        icons_map[key] = rel_out

                fkey = f"{modid}:{norm_key(stem)}"
                if norm_key(stem) and (fkey not in icons_fuzzy or kind == "items"):
                    icons_fuzzy[fkey] = rel_out

                # Сохраняем оригинальный регистр имени файла как запасной вариант
                key_main = f"{modid}:{full_stem}"
                items_by_key.setdefault(key_main, {
                    "mod": modid,
                    "rawName": clean_id_part(rel_png.replace("/", "_")),
                    "kind": "item" if kind == "items" else "block",
                    "icon": rel_out,
                })
    except Exception as e:
        print(f"  [!] Пропущен {jar_path.name}: {e}")


def find_icon_for_id(mod: str, item: str, icons_map: dict, icons_fuzzy: dict) -> str:
    m_low = mod.lower()
    i_low = item.lower()
    clean = re.sub(r"^(item|tile)\.", "", i_low)

    for cand in (i_low, clean, clean.replace(".", "_"), clean.split(".")[-1]):
        hit = icons_map.get(f"{m_low}:{cand}")
        if hit:
            return hit

    # Нечёткий подбор (напр. itemPartCircuit -> circuit.png)
    nk = norm_key(clean)
    if nk:
        hit = icons_fuzzy.get(f"{m_low}:{nk}")
        if hit:
            return hit
        # Поиск по вхождению
        prefix = f"{m_low}:"
        for k, v in icons_map.items():
            if k.startswith(prefix):
                name_part = k[len(prefix):]
                if len(name_part) >= 4 and name_part in nk:
                    return v
    return ""


def parse_nei_dumps(client_dir: Path) -> list:
    """Читает NEI CSV-дампы из dumps/itempanel*.csv и dumps/item*.csv."""
    dumps_dir = client_dir / "dumps"
    if not dumps_dir.exists():
        return []
    found = {}
    # Сначала читаем item.csv / block.csv (базовые meta=0), затем itempanel*.csv (перезаписывает с точными meta и именами!)
    files = sorted(dumps_dir.glob("*.csv"), key=lambda p: (1 if "panel" in p.name.lower() else 0, p.name.lower()))
    for p in files:
        low = p.name.lower()
        if "item" not in low and "block" not in low:
            continue
        try:
            with open(p, "r", encoding="utf-8", errors="ignore", newline="") as f:
                reader = csv.DictReader(f)
                if not reader.fieldnames:
                    continue
                for row in reader:
                    raw_id = (
                        row.get("Item Name")
                        or row.get("Name")
                        or row.get("name")
                        or ""
                    ).strip()
                    if ":" not in raw_id:
                        continue
                    mod, item = raw_id.split(":", 1)
                    if not mod or not item or raw_id == "minecraft:air":
                        continue
                    dmg_s = (
                        row.get("Item meta")
                        or row.get("Item Meta")
                        or row.get("Meta")
                        or row.get("Damage")
                        or row.get("meta")
                        or "0"
                    ).strip()
                    dmg = int(dmg_s) if dmg_s.isdigit() else 0
                    label = (
                        row.get("Display Name")
                        or row.get("displayName")
                        or row.get("Unlocalized Name")
                        or ""
                    ).strip()
                    label = re.sub(r"§.", "", label).strip()
                    if label.lower() == "null":
                        label = ""
                    key = (mod, item, dmg)
                    found[key] = {"mod": mod, "item": item, "dmg": dmg, "label": label}
        except Exception as e:
            print(f"  [!] Ошибка чтения {p.name}: {e}")
    return list(found.values())


def parse_ae_crafters_json(client_dir: Path) -> list:
    """Извлекает реальные серверные ID + damage (включая все уровни панелей) из config/ae_crafters.json."""
    path = client_dir / "config" / "ae_crafters.json"
    if not path.exists():
        return []
    found = {}
    try:
        data = json.loads(path.read_text(encoding="utf-8", errors="ignore"))
    except Exception as e:
        print(f"  [!] Ошибка чтения ae_crafters.json: {e}")
        return []

    def add_obj(obj, label=""):
        if not isinstance(obj, dict):
            return
        raw_id = str(obj.get("id") or "").strip()
        if ":" not in raw_id or raw_id == "minecraft:air":
            return
        mod, item = raw_id.split(":", 1)
        try:
            dmg = int(obj.get("damage") or obj.get("meta") or 0)
        except Exception:
            dmg = 0
        key = (mod, item, dmg)
        existing = found.get(key)
        if not existing or (not existing.get("label") and label):
            found[key] = {"mod": mod, "item": item, "dmg": dmg, "label": label}

    crafters = data.get("crafters", {})
    if isinstance(crafters, dict):
        for crafter in crafters.values():
            recipes = crafter.get("recipes", {}) if isinstance(crafter, dict) else {}
            if not isinstance(recipes, dict):
                continue
            for rkey, rec in recipes.items():
                if not isinstance(rec, dict):
                    continue
                res = rec.get("result")
                label = ""
                m_panel = re.match(r"^panel_(\d+)_lvl$", str(rkey))
                if m_panel:
                    label = f"Солнечная панель {m_panel.group(1)}-го уровня"
                add_obj(res, label=label)
                for ing in rec.get("ingredients") or []:
                    add_obj(ing)
    return list(found.values())


def parse_minetweaker_files(client_dir: Path) -> list:
    """Извлекает реальные ID <mod:item:dmg> из minetweaker.log и scripts/*.zs."""
    found = {}
    pattern = re.compile(r"<([A-Za-z0-9_.\-]+):([A-Za-z0-9_.\-]+)(?::(\d+))?>")
    paths = [client_dir / "minetweaker.log"]
    scripts_dir = client_dir / "scripts"
    if scripts_dir.exists():
        paths.extend(scripts_dir.glob("*.zs"))

    for log_path in paths:
        if not log_path.exists() or log_path.stat().st_size == 0:
            continue
        text = log_path.read_text(encoding="utf-8", errors="ignore")
        for m in pattern.finditer(text):
            mod, item, dmg_s = m.group(1), m.group(2), m.group(3)
            if mod.lower() in {"ore", "liquid", "gas"}:
                continue
            dmg = int(dmg_s) if dmg_s and dmg_s.isdigit() else 0
            found[(mod, item, dmg)] = {"mod": mod, "item": item, "dmg": dmg, "label": ""}
    return list(found.values())


def parse_local_lua_items(home_dir: Path) -> list:
    """Подтягивает проверенные игровые ID из shopItems.txt, currencies.txt и hyperion_ac.dat."""
    found = {}
    if not home_dir.exists():
        return []
    kv_re = re.compile(r'([A-Za-z_][A-Za-z0-9_]*)\s*=\s*("((?:\\.|[^"\\])*)"|(-?\d+(?:\.\d+)?))')
    obj_re = re.compile(r"\{([^{}]*)\}")

    for fname in ("shopItems.txt", "currencies.txt", "hyperion_ac.dat"):
        p = home_dir / fname
        if not p.exists():
            continue
        text = p.read_text(encoding="utf-8", errors="ignore")
        for om in obj_re.finditer(text):
            fields = {}
            for km in kv_re.finditer(om.group(1)):
                k = km.group(1)
                if km.group(3) is not None:
                    fields[k] = km.group(3)
                elif km.group(4) is not None:
                    fields[k] = km.group(4)
            full_id = fields.get("id") or fields.get("name") or ""
            if ":" not in full_id:
                continue
            mod, item = full_id.split(":", 1)
            dmg_s = str(fields.get("dmg", "0"))
            dmg = int(float(dmg_s)) if re.match(r"^\d+(\.\d+)?$", dmg_s) else 0
            label = re.sub(r"§.", "", fields.get("displayName") or fields.get("label") or "").strip()
            found[(mod, item, dmg)] = {"mod": mod, "item": item, "dmg": dmg, "label": label}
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

    print("=== LOLY SHOP & HYPERION Catalog Dumper v2 ===")
    print(f"Клиент: {CLIENT_DIR}")
    print(f"Вывод:  {OUT_DIR}")
    print()

    lang_ru = {}
    lang_en = {}
    icons_map = {}
    icons_fuzzy = {}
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
        scan_archive(jar, lang_ru, lang_en, icons_map, icons_fuzzy, items_by_key, extract_icons=True)

    print()
    print(f"Русских переводов: {len(lang_ru)} | Английских: {len(lang_en)} | Иконок: {len(icons_map)}")

    catalog = []
    seen = set()
    verified_by_mod_name = {}

    def norm_label(s: str) -> str:
        return re.sub(r"[^a-zа-яё0-9]+", " ", (s or "").lower()).strip()

    def add_verified(entries, source_tag):
        added = 0
        for entry in entries:
            mod = entry["mod"]
            item = entry["item"]
            dmg = entry["dmg"]
            full_id = f"{mod}:{item}"
            dedup = (full_id, dmg)
            if dedup in seen:
                continue
            seen.add(dedup)
            icon_path = find_icon_for_id(mod, item, icons_map, icons_fuzzy)
            disp = entry.get("label") or lookup_display_name(mod, re.sub(r"^(item|tile)\.", "", item), lang_ru, lang_en)
            rec = {
                "id": full_id,
                "dmg": dmg,
                "displayName": disp,
                "mod": mod.lower(),
                "modName": MOD_NICE_NAMES.get(mod.lower(), mod),
                "icon": icon_path,
                "realId": True,
                "source": source_tag,
            }
            catalog.append(rec)
            nlab = norm_label(disp)
            if nlab:
                verified_by_mod_name.setdefault((mod.lower(), nlab), []).append(rec)
            added += 1
        return added

    nei_items = parse_nei_dumps(CLIENT_DIR)
    print(f"Точных ID из NEI dumps/*.csv: {len(nei_items)}")
    add_verified(nei_items, "nei")

    crafter_items = parse_ae_crafters_json(CLIENT_DIR)
    print(f"Точных ID из config/ae_crafters.json: {len(crafter_items)}")
    add_verified(crafter_items, "ae_crafters")

    lua_items = parse_local_lua_items(HOME_DIR)
    print(f"Проверенных ID из shopItems/hyperion: {len(lua_items)}")
    add_verified(lua_items, "verified")

    mt_items = parse_minetweaker_files(CLIENT_DIR)
    print(f"ID из minetweaker.log/scripts: {len(mt_items)}")
    add_verified(mt_items, "minetweaker")

    has_itempanel = any("panel" in p.name.lower() for p in (CLIENT_DIR / "dumps").glob("*.csv")) if (CLIENT_DIR / "dumps").exists() else False
    if not has_itempanel:
        print()
        print("  [!] Совет: item.csv хранит только meta=0 (без подтипов, напр. панелей 2-10 ур. и процессоров).")
        print("      Чтобы вытянуть ВСЕ предметы сервера с точными ID:dmg и русскими названиями:")
        print("      В игре: Инвентарь -> Опции (NEI) -> Инструменты -> Дампы -> Item Panel (Панель предметов) -> Дамп (CSV)")
        print("      Потом снова запусти run_dump.bat (и push_all.bat чтобы залить catalog.json).")
        print()

    # Отсеиваем служебные/лишние текстуры (грани блоков, состояния, анимации, GUI и т.п.)
    junk_re = re.compile(
        r"("
        r"^(destroy_stage|water_|lava_|fire_layer|portal|missingno|particle|gui_|bg_|background|button_|slot_|bar_|progress_|font|ascii|colormap|foliage|grasscolor|watercolor|lightmap|glint|enchant|break_|crack_|flowing_|still_|ctm_|connected_)"
        r"|(_top|_bottom|_bot|_side|_front|_back|_north|_south|_east|_west|_left|_right|_inner|_outer|_overlay|_mask|_shadow|_glow|_anim\w*|_flow\w*|_still|_stage_?\d+|_layer_?\d*|_active|_inactive|_idle|_lit|_unlit|_on|_off|_powered|_unpowered|_open|_closed|_connected|_ctm)\d*$"
        r"|(_overlay|_mask|_anim|_flow|_stage_?\d+|_destroy)"
        r"|^[0-9_]+$"
        r")",
        re.IGNORECASE,
    )
    skipped_junk = 0
    skipped_dups = 0
    attached_icons = 0

    # Остальные предметы по текстурам и модам (помечаем realId = False)
    # Если текстура по (мод, русское название) совпадает с реальным игровым ID (напр. AE2 ItemMultiMaterial:22),
    # переносим иконку на настоящий ID и не создаём дубль с неправильным ID.
    for key, info in sorted(items_by_key.items()):
        mod = info["mod"]
        raw = info["rawName"]
        if junk_re.search(raw):
            skipped_junk += 1
            continue
        disp = lookup_display_name(mod, raw, lang_ru, lang_en)
        nlab = norm_label(disp)
        key_mn = (mod.lower(), nlab)
        if nlab and key_mn in verified_by_mod_name:
            for ve in verified_by_mod_name[key_mn]:
                if not ve.get("icon") and info["icon"]:
                    ve["icon"] = info["icon"]
                    attached_icons += 1
            skipped_dups += 1
            continue

        full_id = f"{mod}:{raw}"
        dedup = (full_id, 0)
        if dedup in seen or any(k[0].lower() == full_id.lower() for k in seen):
            continue
        seen.add(dedup)
        catalog.append({
            "id": full_id,
            "dmg": 0,
            "displayName": disp,
            "mod": mod,
            "modName": MOD_NICE_NAMES.get(mod, mod),
            "icon": info["icon"],
            "realId": False,
            "source": "texture",
        })

    # Второй проход: для оставшихся точных ID без иконки пытаемся добрать её через обратный поиск по названию в .lang
    lang_by_mod_norm = {}
    for src in (lang_ru, lang_en):
        for lk, lv in src.items():
            nl = norm_label(lv)
            if not nl:
                continue
            parts = lk.split(".")
            if len(parts) >= 3:
                lang_by_mod_norm.setdefault(nl, []).append(parts[-2])
    for rec in catalog:
        if rec.get("realId") and not rec.get("icon"):
            nl = norm_label(rec.get("displayName", ""))
            for cand_name in lang_by_mod_norm.get(nl, []):
                hit = find_icon_for_id(rec["mod"], cand_name, icons_map, icons_fuzzy)
                if hit:
                    rec["icon"] = hit
                    attached_icons += 1
                    break

    payload = {
        "generatedAt": __import__("datetime").datetime.now().strftime("%Y-%m-%d %H:%M"),
        "total": len(catalog),
        "verified": sum(1 for x in catalog if x.get("realId")),
        "items": catalog,
    }

    with open(CATALOG_PATH, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))

    print(
        f"ГОТОВО! Предметов в catalog.json: {len(catalog)} "
        f"(точных ID из игры: {payload['verified']}, подтянуто иконок к ID: {attached_icons}, "
        f"убрано дублей: {skipped_dups}, отсеяно мусора: {skipped_junk})"
    )
    print(f"Иконки лежат в: {ICONS_DIR}")


if __name__ == "__main__":
    main()

"""건물 모습(외벽·창문·1층·차양) 고르기.

- 거리뷰 사진으로 맞춘 건물: data/building_styles.json (source "user-photo") — 규칙보다 앞선다.
- 나머지: 국토부 데이터(용도·층수·구조·연도)로 고르는 규칙 (source "rule", estimated).
규칙은 위에서부터 처음 맞는 줄을 쓴다. 후보가 여럿이면 건물 id의 crc32로 고른다(늘 같은 결과).
"""
from __future__ import annotations

import json
import zlib
from pathlib import Path

WALLS = ("brick_red", "brick_brown", "tile_white", "tile_sky", "stone_beige", "stone_pink", "paint_blue",
         "panel_terracotta", "concrete_grey", "apt_white", "paint_yellow")
WINDOWS = ("punched", "band", "curtain", "apt_grid")
GROUNDS = ("same", "shop", "pilotis")
AWNINGS = ("red", "yellow", "green", "none")

SHOP_WALLS = ("brick_red", "tile_white", "tile_sky", "stone_beige", "brick_red", "stone_pink", "paint_blue", "tile_white")
SHOP_WINDOWS = ("punched", "band")
SHOP_AWNINGS = ("red", "yellow", "green")
NEW_VILLA_WALLS = ("stone_beige", "tile_white", "concrete_grey")
HOUSE_WALLS = ("brick_red", "brick_red", "brick_brown")  # 사진 동네: 짙은 적갈색 벽돌이 가장 많음
OTHER_WALLS = ("concrete_grey", "stone_beige")


def pick(key: str, choices: tuple) -> str:
    return choices[zlib.crc32(key.encode()) % len(choices)]


def _style(wall, window, ground, awning="none", source="rule") -> dict:
    return {"wall": wall, "window": window, "ground": ground, "awning": awning,
            "source": source, "estimated": source == "rule"}


def rule_style(rec: dict) -> dict:
    """rec 키: kind, floors, use_code, structure, year, is_apt, id (없으면 None)."""
    key = str(rec.get("id") or "")
    code = rec.get("use_code") or ""
    floors = int(rec.get("floors") or 0)
    if not floors and rec.get("height"):
        floors = int(round(float(rec["height"]) / 3.0))
    year = rec.get("year")
    brick = (rec.get("structure") or "").startswith("벽돌")
    shop = code[:2] in ("03", "04", "07")
    if rec.get("kind") == "elementary" or code[:2] == "10":
        return _style("brick_red", "band", "same")
    if code[:5] == "02001" or rec.get("is_apt") or floors >= 12 or (rec.get("kind") == "apartment" and floors >= 12):
        return _style("apt_white", "apt_grid", "same")
    if code[:2] == "14" or (shop and floors >= 6):
        return _style("concrete_grey", "curtain", "shop", pick(key + "a", SHOP_AWNINGS))
    if shop:
        return _style(pick(key, SHOP_WALLS), pick(key + "w", SHOP_WINDOWS), "shop", pick(key + "a", SHOP_AWNINGS))
    if code[:2] == "02" and year and year >= 2000 and not brick:
        return _style(pick(key, NEW_VILLA_WALLS), "punched", "pilotis")
    if code[:2] in ("01", "02") or rec.get("kind") == "house":
        return _style(pick(key, HOUSE_WALLS), "punched", "same")
    return _style(pick(key, OTHER_WALLS), "punched", "same")


def _check(entry: dict) -> None:
    for k, allowed in (("wall", WALLS), ("window", WINDOWS), ("ground", GROUNDS), ("awning", AWNINGS)):
        if entry.get(k) not in allowed:
            raise SystemExit(f"building_styles.json: id {entry.get('id')}의 {k}={entry.get(k)!r}는 사전에 없음 {allowed}")


def load_styles(path: Path) -> dict[str, dict]:
    """사진으로 맞춘 표 → {id: 항목}. 사전에 없는 값이면 멈춘다."""
    path = Path(path)
    if not path.exists():
        return {}
    out = {}
    for e in json.loads(path.read_text()):
        _check(e)
        out[str(e["id"])] = e
    return out


def style_for(rec: dict, table: dict) -> dict:
    e = table.get(str(rec.get("id")))
    if e is None:
        return rule_style(rec)
    s = _style(e["wall"], e["window"], e["ground"], e.get("awning", "none"), source="user-photo")
    if e.get("label"):
        s["label"] = e["label"]
    return s

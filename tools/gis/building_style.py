"""건물 모습(외벽·창문·1층·차양) 고르기.

- 거리뷰 사진으로 맞춘 건물: data/building_styles.json (source "user-photo") — 규칙보다 앞선다.
- 나머지: 국토부 데이터(용도·층수·구조·연도)로 고르는 규칙 (source "rule", estimated).
규칙은 위에서부터 처음 맞는 줄을 쓴다. 후보가 여럿이면 건물 id의 crc32로 고른다(늘 같은 결과).
"""
from __future__ import annotations

import json
import math
import random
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


# ---- 옥상·외벽 변화 (build_map.py가 씀). 실제 자료가 없어 건물 중심 좌표로 정한 값(게임 추정).
ROOF_TONES = ("Roof", "RoofA", "RoofB")  # 평지붕 색: 회색 콘크리트, 적갈색 방수, 짙은 슬레이트
BUILD_MARGIN = 0.6   # 옥상 물체는 가장자리에서 이만큼 안쪽
ITEM_GAP = 0.4       # 옥상 물체끼리 떨어진 간격


def building_key(poly) -> str:
    """건물 id가 mesh_input에 없어 외곽 꼭짓점 평균(0.1m)으로 결정적 키를 만든다."""
    xs = [float(p[0]) for p in poly]
    ys = [float(p[1]) for p in poly]
    return f"{sum(xs) / len(xs):.1f},{sum(ys) / len(ys):.1f}"


def roof_tone(key: str) -> str:
    return ROOF_TONES[zlib.crc32((key + "r").encode()) % len(ROOF_TONES)]


def facade_tint(key: str, style: dict) -> tuple:
    """외벽 색 곱(0.93~1.06 안, 살짝 따뜻하거나 차갑게). 거리뷰로 맞춘 건물은 1을 그대로 둔다."""
    if style.get("source") == "user-photo":
        return (1.0, 1.0, 1.0)
    rng = random.Random(zlib.crc32((key + "t").encode()))
    base = rng.uniform(0.93, 1.06)
    return (base * rng.uniform(0.97, 1.03), base, base * rng.uniform(0.95, 1.03))


def shop_shutter(key: str) -> bool:
    """상가 1층 진열창 위 셔터 유무 (약 40%)."""
    return random.Random(zlib.crc32((key + "s").encode())).random() < 0.4


def _area(poly) -> float:
    n = len(poly)
    return abs(sum(poly[i][0] * poly[(i + 1) % n][1] - poly[(i + 1) % n][0] * poly[i][1] for i in range(n))) / 2


def _inside(x, y, poly) -> bool:
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            inside = not inside
    return inside


def _edge_dist(x, y, poly) -> float:
    best = float("inf")
    n = len(poly)
    for i in range(n):
        ax, ay = poly[i]
        bx, by = poly[(i + 1) % n]
        dx, dy = bx - ax, by - ay
        L2 = dx * dx + dy * dy or 1e-9
        t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / L2))
        best = min(best, math.hypot(ax + t * dx - x, ay + t * dy - y))
    return best


def _rect_fits(rect, poly, placed) -> bool:
    x0, y0, x1, y1 = rect
    corners = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    for x, y in corners:
        if not _inside(x, y, poly) or _edge_dist(x, y, poly) < BUILD_MARGIN:
            return False
    for px0, py0, px1, py1 in placed:  # 겹치지 않게 (간격 포함)
        if x0 < px1 + ITEM_GAP and px0 < x1 + ITEM_GAP and y0 < py1 + ITEM_GAP and py0 < y1 + ITEM_GAP:
            return False
    return True


def roof_items(poly, height: float, style: dict, key: str) -> list[dict]:
    """평지붕 위 물체: 계단실(옥탑)·물탱크·실외기·기계실. 외곽 안쪽에만, 키로 결정적.

    poly: 외곽 [(x, y)] (같은 좌표계), height: 벽 윗면 높이(m). 반환 z0은 '난간 윗면(height+0.3)'부터의 높이.
    각 항목: {"kind": stair|tank|mech, "x0","y0","x1","y1", "h"(솟는 높이)}.
    """
    area = _area(poly)
    if area < 45 or height < 6:
        return []
    rng = random.Random(zlib.crc32((key + "o").encode()))
    wants: list[tuple[str, float, float, float]] = []  # (종류, 가로, 세로, 높이)
    if style.get("window") == "apt_grid":  # 아파트: 옥탑 기계실 정도
        wants.append(("mech", 2.6, 2.6, 1.8))
    elif style.get("window") == "band" and style.get("wall") == "brick_red":  # 학교형
        wants.append(("stair", 3.0, 3.0, 2.4))
    else:
        if rng.random() < 0.6:
            s = rng.uniform(2.2, 3.0)
            wants.append(("stair", s, s * rng.uniform(0.8, 1.1), 2.2))
        if height >= 9 and area >= 60 and rng.random() < 0.5:
            wants.append(("tank", 1.4, 1.4, 1.3))
        for _ in range(rng.randint(0, 2) if area >= 50 else 0):
            wants.append(("mech", 0.9, 0.6, 0.7))
    xs = [p[0] for p in poly]
    ys = [p[1] for p in poly]
    out: list[dict] = []
    placed: list[tuple] = []
    for kind, w, d, h in wants:
        for _ in range(60):
            cx = rng.uniform(min(xs), max(xs))
            cy = rng.uniform(min(ys), max(ys))
            rect = (cx - w / 2, cy - d / 2, cx + w / 2, cy + d / 2)
            if _rect_fits(rect, poly, placed):
                placed.append(rect)
                out.append({"kind": kind, "x0": rect[0], "y0": rect[1], "x1": rect[2], "y1": rect[3], "h": h})
                break
    return out

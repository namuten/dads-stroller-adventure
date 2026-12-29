"""mesh_input.json → 청크별 지도 GLB (assets/models/map/Map_00.glb …).

Run (stroller_game/ 에서):
  blender -b --factory-startup --python tools/blender/build_map.py -- data/osm/mesh_input.json assets/models/map [--render OUT_DIR]

좌표: 입력 (x, z)는 Godot 기준(x = 동, z = −북). Blender로는 (x, −z, 높이)로 옮기고
export_yup=True로 내보내면 Godot에서 다시 (x, 높이, z)가 된다. 원점 = 로컬 (0,0)이라 청크를 옮길 필요 없음.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "gis"))
from building_style import building_key, facade_tint, roof_items, roof_tone, shop_shutter  # noqa: E402

import bmesh
import bpy
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

TERRAIN = None  # main에서 data/terrain.json (없으면 평지)


def ground_z(x, y):
    """Blender (x, y)의 땅 높이. 식은 build_terrain.height_at / terrain.gd와 같다."""
    if TERRAIN is None:
        return 0.0
    t = TERRAIN
    u = min(max((x - t["x0"]) / t["cell"], 0.0), t["nx"] - 1.001)
    v = min(max((-y - t["z0"]) / t["cell"], 0.0), t["nz"] - 1.001)
    i, j = int(u), int(v)
    fx, fz = u - i, v - j
    h, n = t["h"], t["nx"]
    a, b, c, d = h[j * n + i], h[j * n + i + 1], h[(j + 1) * n + i], h[(j + 1) * n + i + 1]
    if fx + fz <= 1.0:
        return a + fx * (b - a) + fz * (c - a)
    return d + (1 - fx) * (c - d) + (1 - fz) * (b - d)

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = ARGS[0] if ARGS else "data/osm/mesh_input.json"
OUT = ARGS[1] if len(ARGS) > 1 else "assets/models/map"
RENDER = ARGS[ARGS.index("--render") + 1] if "--render" in ARGS else None

# 재질: 이름 고정 (Godot에서 이름으로 찾을 수 있게)
COLORS = {
    "Asphalt": (0.20, 0.21, 0.23), "Paving": (0.70, 0.60, 0.52), "Curb": (0.62, 0.62, 0.60),
    "Stripe": (0.92, 0.92, 0.90), "StripeYellow": (0.95, 0.75, 0.1), "AsphaltRed": (0.52, 0.22, 0.2), "Marking": (0.93, 0.74, 0.10), "Grass": (0.42, 0.62, 0.33),
    "Ground": (0.74, 0.71, 0.66), "Dirt": (0.76, 0.64, 0.45),
    "Roof": (0.50, 0.52, 0.55), "RoofA": (0.55, 0.33, 0.25), "RoofB": (0.30, 0.32, 0.36),
    "Stair": (0.84, 0.82, 0.78), "Tank": (0.36, 0.42, 0.48), "Mech": (0.62, 0.64, 0.66),
    "Fence": (0.22, 0.42, 0.30), "FenceBase": (0.72, 0.70, 0.66),
}
# 건물 모습 (mesh_input style): 외벽 재질 이름 Wall_<wall>__<window> — Godot이 이름으로 셰이더(창문·벽돌)를 씌운다
WALL_COLORS = {"brick_red": (0.42, 0.14, 0.09), "brick_brown": (0.33, 0.19, 0.12), "tile_white": (0.86, 0.85, 0.81),
               "tile_sky": (0.62, 0.78, 0.86), "stone_beige": (0.76, 0.68, 0.53), "stone_pink": (0.78, 0.55, 0.48),
               "paint_blue": (0.36, 0.45, 0.78), "panel_terracotta": (0.55, 0.2, 0.11), "concrete_grey": (0.55, 0.57, 0.58),
               "apt_white": (0.9, 0.9, 0.88), "paint_yellow": (0.86, 0.7, 0.3)}
EXTRA_COLORS = {"Shop_glass": (0.2, 0.3, 0.34), "Pilotis_dark": (0.12, 0.12, 0.13), "Pillar": (0.6, 0.6, 0.6),
                "Awning_red": (0.75, 0.12, 0.1), "Awning_yellow": (0.95, 0.75, 0.1), "Awning_green": (0.15, 0.5, 0.25)}
GROUND_H = 3.0
# 층(레이어) → (재질, 바닥 높이, 윗면 높이). 바닥 == 윗면이면 판, 다르면 벽까지 압출
LAYERS = {
    "ground": ("Ground", 0.0, 0.02), "dirt": ("Dirt", 0.0, 0.03), "road": ("Asphalt", 0.0, 0.0), "road_zone": ("AsphaltRed", 0.0, 0.0),
    "marking": ("Marking", 0.03, 0.03), "crosswalk_stripe": ("Stripe", 0.03, 0.03),
    "crosswalk_stripe_yellow": ("StripeYellow", 0.03, 0.03),
    "sidewalk": ("Paving", 0.0, 0.15), "curb": ("Curb", 0.0, 0.2), "green": ("Grass", 0.0, 0.12),
    "fence": ("FenceBase", 0.0, 0.5),  # 학교 담장 아래 콘크리트 턱 (위 철망은 FENCE_MESH)
}
FENCE_MESH = ("Fence", 0.5, 1.8)  # 담장 위 철망: fence_line 선 위 한 장짜리 세로 판(두께·윗면 없음), Godot에서 반투명·양면
FLOOR = 3.0


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if name in COLORS:
            col = COLORS[name]
        elif name in EXTRA_COLORS:
            col = EXTRA_COLORS[name]
        else:  # Wall_<wall>__<window>
            col = WALL_COLORS[name[5:].split("__")[0]]
        bsdf.inputs["Base Color"].default_value = (*col, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.9
    return m


class ChunkMesh:
    def __init__(self):
        self.bm = bmesh.new()
        self.mats: list[str] = []
        self.col = self.bm.loops.layers.color.new("Tint")  # 건물별 외벽 색 곱(rgb). 상가 1층은 r=0이면 셔터
        self.uv = self.bm.loops.layers.uv.new("Base")  # u = 이 점이 딛고 선 땅 높이(m). 셰이더가 창문·철망 높이를 여기서부터 잰다
        self.tint = (1.0, 1.0, 1.0, 1.0)

    def _paint(self, f):
        for loop in f.loops:
            loop[self.col] = self.tint

    def drape(self):
        """지금까지 넣은 면(바닥·담장)을 지형 격자선으로 자른 뒤 땅 높이만큼 들어 올린다.
        모든 층이 같은 삼각형 평면 위에 놓여 도로·인도·차선이 서로 파묻히지 않는다."""
        if TERRAIN is None or not self.bm.verts:
            return
        c = TERRAIN["cell"]
        xs = [v.co.x for v in self.bm.verts]
        ys = [v.co.y for v in self.bm.verts]
        ds = [v.co.x - v.co.y for v in self.bm.verts]  # x + z (z = -y)

        def cut(lo, hi, co, no):
            for k in range(math.floor(lo / c) + 1, math.ceil(hi / c)):
                geom = self.bm.verts[:] + self.bm.edges[:] + self.bm.faces[:]
                bmesh.ops.bisect_plane(self.bm, geom=geom, dist=1e-4, plane_co=co(k * c), plane_no=no)

        cut(min(xs), max(xs), lambda q: (q, 0, 0), (1, 0, 0))
        cut(min(ys), max(ys), lambda q: (0, q, 0), (0, 1, 0))
        cut(min(ds), max(ds), lambda q: (q, 0, 0), (1, -1, 0))
        for v in self.bm.verts:
            v.co.z += ground_z(v.co.x, v.co.y)
        for f in self.bm.faces:
            for loop in f.loops:
                loop[self.uv].uv = (ground_z(loop.vert.co.x, loop.vert.co.y), 0.0)

    def lift(self, first_face, first_vert, base):
        """first_* 뒤에 넣은 면(건물 하나)을 통째로 base만큼 올린다(지붕·층은 수평 유지)."""
        self.bm.verts.ensure_lookup_table()
        self.bm.faces.ensure_lookup_table()
        for i in range(first_vert, len(self.bm.verts)):
            self.bm.verts[i].co.z += base
        for i in range(first_face, len(self.bm.faces)):
            for loop in self.bm.faces[i].loops:
                loop[self.uv].uv = (base, 0.0)

    def _mi(self, name):
        if name not in self.mats:
            self.mats.append(name)
        return self.mats.index(name)

    def face(self, pts, mat):
        vs = [self.bm.verts.new(p) for p in pts]
        try:
            f = self.bm.faces.new(vs)
        except ValueError:
            return None
        f.material_index = self._mi(mat)
        self._paint(f)
        return f

    def flat(self, ring, h, mat):
        """ring: Blender XY 반시계 → 윗면(+Z)."""
        if len(ring) == 3:
            self.face([(x, y, h) for x, y in ring], mat)
            return
        # 오목한 다각형도 겹침·빈틈 없이: mathutils 다각형 분할(bmesh triangulate는 오목 ngon에서 면이 겹쳤음)
        tris = tessellate_polygon([[Vector((x, y, 0.0)) for x, y in ring]])
        vs = [self.bm.verts.new((x, y, h)) for x, y in ring]
        mi = self._mi(mat)
        for a, b, c in tris:
            (ax, ay), (bx, by), (cx, cy) = ring[a], ring[b], ring[c]
            if (bx - ax) * (cy - ay) - (by - ay) * (cx - ax) < 0:
                b, c = c, b
            try:
                f = self.bm.faces.new((vs[a], vs[b], vs[c]))
            except ValueError:
                continue
            f.material_index = mi
            self._paint(f)

    def walls(self, ring, z0, z1, mat, window=False, window_mat="WindowBand"):
        n = len(ring)
        for i in range(n):
            a, b = ring[i], ring[(i + 1) % n]
            length = math.dist(a, b)
            if length < 1e-3:
                continue
            levels = [z0, z1]
            mats = [mat]
            if window and length >= 2.0 and z1 - z0 >= FLOOR:
                levels, mats = [z0], []
                z = z0
                while z + FLOOR <= z1 + 1e-6:
                    levels += [z + 1.0, z + 2.2, z + FLOOR]
                    mats += [mat, window_mat, mat]
                    z += FLOOR
                if levels[-1] < z1 - 1e-6:
                    levels.append(z1)
                    mats.append(mat)
            for (lo, hi), m in zip(zip(levels[:-1], levels[1:]), mats):
                self.face([(a[0], a[1], lo), (b[0], b[1], lo), (b[0], b[1], hi), (a[0], a[1], hi)], m)

    def to_object(self, name):
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(material(m))
        for p in me.polygons:
            p.use_smooth = False
        obj = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(obj)
        return obj


def pillar(cm, x, y, h, w=0.4):
    """필로티 모서리 기둥 (0.4m 각기둥)."""
    sq = [(x - w / 2, y - w / 2), (x + w / 2, y - w / 2), (x + w / 2, y + w / 2), (x - w / 2, y + w / 2)]
    cm.walls(sq, 0.0, h, "Pillar")


def front_edges(ring, front, max_edges=2):
    """길(front 점) 쪽을 바라보는 벽 가운데 가장 가까운 것 최대 2개 (반시계 링: 바깥 법선 = (dy, -dx))."""
    out = []
    n = len(ring)
    for i in range(n):
        a, c = ring[i], ring[(i + 1) % n]
        L = math.dist(a, c)
        if L < 2.0:
            continue
        nx, ny = (c[1] - a[1]) / L, -(c[0] - a[0]) / L
        mx, my = (a[0] + c[0]) / 2, (a[1] + c[1]) / 2
        tx, ty = front[0] - mx, front[1] - my
        d = math.hypot(tx, ty) or 1.0
        if (nx * tx + ny * ty) / d > 0.5:
            out.append((d, a, c))
    out.sort()
    if not out:
        return []
    return [(a, c) for d, a, c in out[:max_edges] if d <= out[0][0] + 4.0]


def awning(cm, a, c, z, mat, depth=1.0, drop=0.27):
    """벽 a→c 바깥으로 1m 나온 차양 (바깥쪽이 15° 정도 낮음). 양면이 보이게 앞뒤 면."""
    L = math.dist(a, c)
    nx, ny = (c[1] - a[1]) / L, -(c[0] - a[0]) / L
    a2 = (a[0] + nx * depth, a[1] + ny * depth)
    c2 = (c[0] + nx * depth, c[1] + ny * depth)
    top = [(a[0], a[1], z), (c[0], c[1], z), (c2[0], c2[1], z - drop), (a2[0], a2[1], z - drop)]
    cm.face(top[::-1], mat)
    cm.face(top, mat)


def to_blender(ring):
    pts = [(x, -z) for x, z in ring]
    area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    return pts if area > 0 else pts[::-1]


def build_chunk(chunk):
    cm = ChunkMesh()
    for layer, (mat, z0, z1) in LAYERS.items():
        for ring in chunk["layers"].get(layer, []):
            if len(ring) < 3:
                continue
            r = to_blender(ring)
            cm.flat(r, z1, mat)
            if z1 > z0:
                cm.walls(r, z0, z1, mat)
    fm, f0, f1 = FENCE_MESH
    for line in chunk["layers"].get("fence_line", []):
        pts = [(x, -z) for x, z in line]
        for a, b in zip(pts[:-1], pts[1:]):
            if math.dist(a, b) >= 1e-3:
                cm.face([(a[0], a[1], f0), (b[0], b[1], f0), (b[0], b[1], f1), (a[0], a[1], f1)], fm)
    cm.drape()
    for b in chunk["layers"].get("buildings", []):
        r = to_blender(b["poly"])
        if len(r) < 3:
            continue
        first_face, first_vert = len(cm.bm.faces), len(cm.bm.verts)
        # 건물 바닥 높이: 길 쪽(front에 가장 가까운 모서리)과 평균의 가운데 — 1층이 길에서 묻히거나 뜨지 않게
        gz = [ground_z(x, y) for x, y in r]
        base = sum(gz) / len(gz)
        if b.get("front"):
            near = min(range(len(r)), key=lambda i: math.dist(r[i], (b["front"][0], -b["front"][1])))
            base = (base + gz[near]) / 2
        h = float(b["height"])
        st = b.get("style") or {"wall": "concrete_grey", "window": "punched", "ground": "same", "awning": "none"}
        key = building_key(b["poly"])
        wall_mat = f"Wall_{st['wall']}__{st['window']}"
        ground = st.get("ground", "same")
        g = min(GROUND_H, h) if ground in ("shop", "pilotis") else 0.0
        cm.tint = (*facade_tint(key, st), 1.0)
        if g > 0:
            if ground == "shop":
                cm.tint = (0.0 if shop_shutter(key) else 1.0, 1.0, 1.0, 1.0)  # r=0 → 셔터 (GLB 내보내기가 alpha를 버려서 r을 씀)
            cm.walls(r, 0.0, g, "Shop_glass" if ground == "shop" else "Pilotis_dark")
            cm.tint = (1.0, 1.0, 1.0, 1.0)
            if ground == "pilotis":
                for x, y in r:  # 모서리 기둥
                    pillar(cm, x, y, g)
            if ground == "shop" and st.get("awning", "none") != "none" and b.get("front"):
                fx, fy = b["front"][0], -b["front"][1]
                for a, c in front_edges(r, (fx, fy)):
                    awning(cm, a, c, g - 0.3, f"Awning_{st['awning']}")
        if h > g:
            cm.tint = (*facade_tint(key, st), 1.0)
            cm.walls(r, g, h, wall_mat)
        # 지붕 띠: 0.3m 난간 + 지붕면 (건물마다 색 하나)
        cm.tint = (1.0, 1.0, 1.0, 1.0)
        roof = roof_tone(key)
        cm.walls(r, h, h + 0.3, roof)
        cm.flat(r, h + 0.3, roof)
        # 옥상 물체: 계단실·물탱크·실외기·기계실 (상자, 외곽 안쪽만)
        for it in roof_items(r, h, st, key):
            z1 = h + 0.3 + it["h"]
            sq = [(it["x0"], it["y0"]), (it["x1"], it["y0"]), (it["x1"], it["y1"]), (it["x0"], it["y1"])]
            mat = {"stair": "Stair", "tank": "Tank", "mech": "Mech"}[it["kind"]]
            cm.walls(sq, h + 0.3, z1, mat)
            cm.flat(sq, z1, mat)
        if min(gz) < base - 0.02:  # 내리막 쪽 빈틈은 기초 벽으로 막는다
            cm.walls(r, min(gz) - base - 0.3, 0.0, "FenceBase")
        cm.lift(first_face, first_vert, base)
    name = f"Map_{chunk['id']:02d}"
    obj = cm.to_object(name)
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    return obj, tris


def export(obj, path):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(filepath=os.path.abspath(path), export_format="GLB", export_yup=True,
                              export_apply=True, use_selection=True, export_animations=False)


def render_views(objs, data, out_dir):
    """학교 앞·도착 지점 확인용 렌더 2장."""
    os.makedirs(out_dir, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE" if "BLENDER_EEVEE" in {e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items} else "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    world = bpy.data.worlds.new("Sky")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.62, 0.78, 0.95, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 1.0
    scene.world = world
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.0
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = 24
    scene.collection.objects.link(cam)
    scene.camera = cam
    for name, (eye, look) in data.items():
        cam.location = Vector(eye)
        d = Vector(look) - Vector(eye)
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.abspath(os.path.join(out_dir, f"{name}.png"))
        bpy.ops.render.render(write_still=True)


def main():
    global TERRAIN
    data = json.loads(open(SRC, encoding="utf-8").read())
    tf = os.path.join(os.path.dirname(SRC), "..", "terrain.json")
    if os.path.exists(tf):
        TERRAIN = json.loads(open(tf, encoding="utf-8").read())
    reset()
    os.makedirs(OUT, exist_ok=True)
    objs, report = [], []
    for chunk in data["chunks"]:
        obj, tris = build_chunk(chunk)
        export(obj, os.path.join(OUT, f"{obj.name}.glb"))
        objs.append(obj)
        report.append((obj.name, tris))
    for name, tris in report:
        print(f"MAP {name} tris={tris}")
    print(f"MAP total_tris={sum(t for _, t in report)} wall_mats={sorted(m.name for m in bpy.data.materials if m.name.startswith('Wall_'))}")
    if RENDER:
        views = json.loads(open(os.path.join(os.path.dirname(SRC), "..", "course.json"), encoding="utf-8").read())
        pts = views["points"]

        def at(s, up, back):
            i = min(int(s), len(pts) - 2)
            (x0, z0), (x1, z1) = pts[max(0, i - back)], pts[i]
            return (x0, -z0, up), (x1, -z1, 1.2)

        school_s = next((sec["from"] + 60 for sec in views["sections"] if sec["type"] == "ginkgo" and sec["to"] - sec["from"] > 100), 300)
        render_views(objs, {"school_front": at(school_s, 4.0, 12), "arrival": at(len(pts) - 3, 6.0, 25)}, RENDER)


main()

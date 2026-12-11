"""Low Poly 게임 에셋 생성 → GLB 내보내기.

Run (stroller_game/ 에서):
  blender -b --factory-startup --python tools/blender/build_assets.py -- assets/models

좌표: Blender +Y = 앞(Godot -Z), Z = 위, 단위 m. 원점 = Godot 배치 기준점.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector

OUT_DIR = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "assets/models"
FPS = 24


# ---------------------------------------------------------------- scene utils

def reset(scene_name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.name = scene_name
    scene.render.fps = FPS
    return scene


_MATS = {}


def mat(name, color, rough=0.8):
    key = (name, tuple(color))
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        bsdf.inputs["Roughness"].default_value = rough
    return m


def _finish(obj, material, parent):
    if material is not None:
        obj.data.materials.append(material)
    for p in obj.data.polygons:
        p.use_smooth = False
    if parent is not None:
        obj.parent = parent
    return obj


def _new_obj(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def box(name, size, loc, material, parent=None, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    obj = _new_obj(name, bm)
    obj.location = loc
    obj.rotation_euler = [math.radians(a) for a in rot]
    return _finish(obj, material, parent)


def cyl(name, r1, r2, depth, loc, material, parent=None, segments=8, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=r1, radius2=r2, depth=depth)
    obj = _new_obj(name, bm)
    obj.location = loc
    obj.rotation_euler = [math.radians(a) for a in rot]
    return _finish(obj, material, parent)


def ico(name, radius, loc, material, parent=None, subdiv=1, jitter=0.0, scale=(1, 1, 1), seed=0):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
    if jitter:
        rnd = random.Random(seed)
        for v in bm.verts:
            v.co += v.co.normalized() * rnd.uniform(-jitter, jitter) * radius
    bmesh.ops.scale(bm, vec=Vector(scale), verts=bm.verts)
    obj = _new_obj(name, bm)
    obj.location = loc
    return _finish(obj, material, parent)


def uvsphere(name, radius, loc, material, parent=None, segs=10, rings=6, scale=(1, 1, 1), half=False):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=radius)
    if half:
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, 0), plane_no=(0, 0, 1), clear_inner=True)
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary])
    bmesh.ops.scale(bm, vec=Vector(scale), verts=bm.verts)
    obj = _new_obj(name, bm)
    obj.location = loc
    return _finish(obj, material, parent)


def prism(name, width, height, depth, loc, material, parent=None):
    """삼각 지붕: X 폭, Z 높이, Y 깊이."""
    bm = bmesh.new()
    w, h, d = width / 2, height, depth / 2
    vs = [bm.verts.new(p) for p in [(-w, -d, 0), (w, -d, 0), (0, -d, h), (-w, d, 0), (w, d, 0), (0, d, h)]]
    for f in [(0, 1, 2), (5, 4, 3), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)]:
        bm.faces.new([vs[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = _new_obj(name, bm)
    obj.location = loc
    return _finish(obj, material, parent)


def rod(name, a, b, radius, material, parent=None, segments=6):
    """점 a→b 를 잇는 원기둥."""
    a, b = Vector(a), Vector(b)
    obj = cyl(name, radius, radius, (b - a).length, (a + b) / 2, material, parent, segments)
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = (b - a).to_track_quat("Z", "Y")
    return obj


def empty(name, loc, parent=None):
    e = bpy.data.objects.new(name, None)
    e.location = loc
    bpy.context.scene.collection.objects.link(e)
    if parent is not None:
        e.parent = parent
    return e


def key_rot(obj, frame, axis, degrees):
    obj.rotation_mode = "XYZ"
    r = list(obj.rotation_euler)
    r["XYZ".index(axis)] = math.radians(degrees)
    obj.rotation_euler = r
    obj.keyframe_insert("rotation_euler", frame=frame)


def set_linear(objs):
    for o in objs:
        ad = o.animation_data
        if ad is None or ad.action is None:
            continue
        for fc in _fcurves(ad.action):
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"


def _fcurves(action):
    # Blender 4.4+ 레이어드 액션 / 이전 버전 모두 지원
    if hasattr(action, "fcurves") and len(action.fcurves) > 0:
        return list(action.fcurves)
    out = []
    for layer in getattr(action, "layers", []):
        for strip in layer.strips:
            for bag in getattr(strip, "channelbags", []):
                out.extend(bag.fcurves)
    return out


def export(filename, frame_end=None):
    os.makedirs(OUT_DIR, exist_ok=True)
    scene = bpy.context.scene
    has_anim = frame_end is not None
    if has_anim:
        scene.frame_start = 1
        scene.frame_end = frame_end
    path = os.path.abspath(os.path.join(OUT_DIR, filename))
    kwargs = dict(filepath=path, export_format="GLB", export_yup=True, export_apply=True,
                  export_animations=has_anim)
    if has_anim:
        # 오브젝트별 액션을 같은 이름의 NLA 트랙으로 묶어 glTF 애니메이션 1개로 내보낸다
        anim_name = scene.name
        for obj in scene.objects:
            ad = obj.animation_data
            if ad is None or ad.action is None:
                continue
            action = ad.action
            slot = getattr(ad, "action_slot", None)
            track = ad.nla_tracks.new()
            track.name = anim_name
            strip = track.strips.new(anim_name, 1, action)
            if slot is not None and hasattr(strip, "action_slot"):
                strip.action_slot = slot
            ad.action = None
        kwargs["export_animation_mode"] = "NLA_TRACKS"
        kwargs["export_force_sampling"] = True
    bpy.ops.export_scene.gltf(**kwargs)
    print(f"EXPORTED {path}")


# ---------------------------------------------------------------- palette

SKIN = (1.0, 0.8, 0.66)
HAIR = (0.18, 0.12, 0.08)
DARK = (0.08, 0.08, 0.1)
WHITE = (0.95, 0.95, 0.95)


# ---------------------------------------------------------------- assets

def build_dad():
    reset("Walk")
    shirt = mat("Shirt", (0.3, 0.5, 0.9))
    pants = mat("Pants", (0.2, 0.22, 0.32))
    skin = mat("Skin", SKIN)
    hair = mat("Hair", HAIR)
    shoe = mat("Shoe", (0.35, 0.22, 0.15))
    black = mat("Eye", DARK)

    root = empty("Dad", (0, 0, 0))
    # 다리 (엉덩이 피벗)
    legs = []
    for side, x in (("L", -0.12), ("R", 0.12)):
        hip = empty(f"Hip_{side}", (x, 0, 0.86), root)
        cyl(f"Leg_{side}", 0.095, 0.08, 0.78, (0, 0, -0.42), pants, hip, 6)
        box(f"Shoe_{side}", (0.14, 0.26, 0.09), (0, 0.05, -0.82), shoe, hip)
        legs.append(hip)
    box("Hips", (0.38, 0.24, 0.16), (0, 0, 0.9), pants, root)
    # 상체 (살짝 앞으로 기울여 유모차를 미는 자세)
    torso = empty("Torso", (0, 0, 0.95), root)
    torso.rotation_euler = (math.radians(-8), 0, 0)  # -X 회전 = 앞(+Y)으로 숙임
    cyl("Chest", 0.2, 0.25, 0.6, (0, 0, 0.3), shirt, torso, 8)
    cyl("Neck", 0.07, 0.07, 0.1, (0, 0, 0.63), skin, torso, 6)
    head = empty("Head", (0, 0, 0.8), torso)
    uvsphere("Face", 0.17, (0, 0, 0), skin, head, 10, 6, scale=(1, 0.95, 1.05))
    uvsphere("Hair", 0.18, (0, -0.02, 0.03), hair, head, 10, 6, scale=(1.02, 1.0, 0.9), half=True)
    box("Nose", (0.04, 0.05, 0.05), (0, 0.17, -0.01), skin, head)
    for x in (-0.06, 0.06):
        box(f"Eye_{x}", (0.03, 0.01, 0.035), (x, 0.162, 0.03), black, head)
    # 팔: 어깨 → 유모차 손잡이(바 위치는 아빠 원점 기준 y=+0.37, z=1.25)
    for side, x in (("L", -0.26), ("R", 0.26)):
        shoulder_world = Vector((x, 0.06, 1.48))
        hand_world = Vector((x * 0.95, 0.37, 1.25))
        rod(f"Arm_{side}", shoulder_world, hand_world, 0.065, shirt, root, 6)
        uvsphere(f"Hand_{side}", 0.06, hand_world, skin, root, 6, 4)

    # 걷기: 1초(25프레임) 루프
    for frame, ang in ((1, 26), (13, -26), (25, 26)):
        key_rot(legs[0], frame, "X", ang)
        key_rot(legs[1], frame, "X", -ang)
    for frame, z in ((1, 0.0), (7, 0.03), (13, 0.0), (19, 0.03), (25, 0.0)):
        root.location.z = z
        root.keyframe_insert("location", index=2, frame=frame)
    export("Dad.glb", 25)


def build_stroller():
    reset("Roll")
    pink = mat("Body", (1.0, 0.55, 0.68))
    pink_dark = mat("Hood", (0.88, 0.4, 0.55))
    seat = mat("Seat", (1.0, 0.92, 0.8))
    frame = mat("Frame", (0.85, 0.85, 0.88), 0.4)
    tire = mat("Tire", (0.12, 0.12, 0.14))
    grip = mat("Grip", (0.2, 0.2, 0.25))

    root = empty("Stroller", (0, 0, 0))
    # 바구니 (좌석)
    box("Basket", (0.6, 0.8, 0.36), (0, 0.9, 0.64), pink, root)
    box("SeatPad", (0.5, 0.66, 0.05), (0, 0.9, 0.83), seat, root)
    box("Rim_F", (0.62, 0.06, 0.08), (0, 1.3, 0.84), pink_dark, root)
    box("Rim_B", (0.62, 0.06, 0.08), (0, 0.5, 0.84), pink_dark, root)
    # 차양 (반구, 뒤쪽 위)
    hood = uvsphere("Canopy", 0.42, (0, 0.62, 0.86), pink_dark, root, 10, 6, scale=(0.78, 1.0, 1.0), half=True)
    hood.rotation_euler = (math.radians(28), 0, 0)
    # 프레임
    for x in (-0.3, 0.3):
        rod(f"Strut_F{x}", (x, 1.2, 0.15), (x, 1.05, 0.5), 0.02, frame, root)
        rod(f"Strut_B{x}", (x, 0.6, 0.15), (x, 0.75, 0.5), 0.02, frame, root)
        rod(f"Handle{x}", (x * 0.85, 0.5, 0.75), (x * 0.85, -0.18, 1.25), 0.025, frame, root)
    rod("Bar", (-0.3, -0.18, 1.25), (0.3, -0.18, 1.25), 0.035, grip, root)
    rod("Axle_F", (-0.32, 1.2, 0.15), (0.32, 1.2, 0.15), 0.015, frame, root)
    rod("Axle_B", (-0.32, 0.6, 0.15), (0.32, 0.6, 0.15), 0.015, frame, root)
    # 바퀴 (피벗 Empty 회전)
    wheels = []
    for i, (x, y) in enumerate(((-0.33, 1.2), (0.33, 1.2), (-0.33, 0.6), (0.33, 0.6))):
        pivot = empty(f"Wheel_{i}", (x, y, 0.15), root)
        cyl(f"Tire_{i}", 0.15, 0.15, 0.07, (0, 0, 0), tire, pivot, 10, rot=(0, 90, 0))
        cyl(f"Hub_{i}", 0.06, 0.06, 0.075, (0, 0, 0), frame, pivot, 6, rot=(0, 90, 0))
        box(f"Spoke_{i}", (0.076, 0.24, 0.025), (0, 0, 0), frame, pivot)  # 회전이 보이도록
        wheels.append(pivot)
    for w in wheels:
        key_rot(w, 1, "X", 0)
        key_rot(w, 25, "X", -360)  # -X 회전 = 앞(+Y)으로 구름
    set_linear(wheels)
    export("Stroller.glb", 25)


def build_daughter():
    reset("Wave")
    dress = mat("Dress", (0.75, 0.55, 0.95))
    skin = mat("Skin", SKIN)
    hat = mat("Hat", (1.0, 0.82, 0.15))
    cheek = mat("Cheek", (1.0, 0.55, 0.6))
    black = mat("Eye", DARK)
    hair = mat("Hair", HAIR)

    root = empty("Daughter", (0, 0, 0))
    cyl("Body", 0.1, 0.15, 0.26, (0, 0, 0.13), dress, root, 8)
    head = empty("Head", (0, 0, 0.38), root)
    uvsphere("Face", 0.14, (0, 0, 0), skin, head, 10, 6)
    uvsphere("HairBack", 0.145, (0, -0.02, 0.01), hair, head, 10, 6, scale=(1, 0.9, 0.9))
    uvsphere("HatTop", 0.15, (0, 0, 0.03), hat, head, 10, 5, half=True)
    cyl("HatBrim", 0.2, 0.2, 0.02, (0, 0.03, 0.03), hat, head, 12)
    for x in (-0.05, 0.05):
        box(f"Eye_{x}", (0.025, 0.01, 0.03), (x, 0.133, 0.0), black, head)
        box(f"Cheek_{x}", (0.04, 0.01, 0.025), (x * 1.6, 0.125, -0.045), cheek, head)
    arms = []
    for side, x in (("L", -0.13), ("R", 0.13)):
        sh = empty(f"Shoulder_{side}", (x, 0, 0.23), root)
        cyl(f"Arm_{side}", 0.035, 0.035, 0.16, (0, 0, 0.08), skin, sh, 6)
        uvsphere(f"Hand_{side}", 0.04, (0, 0, 0.17), skin, sh, 6, 4)
        arms.append((sh, -1 if x < 0 else 1))
    # 2초 루프: 양손 흔들기 + 고개 까딱
    for frame, a in ((1, 25), (13, 55), (25, 25), (37, 55), (49, 25)):
        for sh, sgn in arms:
            key_rot(sh, frame, "Y", sgn * a)
    for frame, t in ((1, 0), (13, 8), (25, 0), (37, -8), (49, 0)):
        key_rot(head, frame, "Y", t)
    export("Daughter.glb", 49)


def vcolor_mat(name, rough=0.8):
    """정점색(Color Attribute "Col")을 바탕색으로 쓰는 흰 재질 — 여러 색 덩어리를 서피스 1개로."""
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        bsdf = nt.nodes.get("Principled BSDF")
        bsdf.inputs["Roughness"].default_value = rough
        attr = nt.nodes.new("ShaderNodeVertexColor")
        attr.layer_name = "Col"
        nt.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    return m


def join_painted(name, parts, parent):
    """parts: [(오브젝트, 정점색 RGB 또는 None)] → 메시 1개. 색이 있는 면은 정점색, None은 흰색(재질 색 그대로)."""
    for obj, color in parts:
        me = obj.data
        attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        c = (*(color or (1.0, 1.0, 1.0)), 1.0)
        for d in attr.data:
            d.color = c
    bpy.ops.object.select_all(action="DESELECT")
    for obj, _ in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = parts[0][0]
    bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = joined.data.name = name
    joined.parent = parent
    return joined


def build_tree():
    """은행나무: 메시 1개(GinkgoTree_Mesh), 서피스 2개(Bark, Leaf=정점색 3가지 노랑) — draw call 줄이기."""
    reset("GinkgoTree")
    bark = mat("Bark", (0.45, 0.33, 0.24))
    leaf = vcolor_mat("Leaf")
    leaf_colors = [(1.0, 0.8, 0.15), (0.98, 0.7, 0.1), (1.0, 0.88, 0.35)]  # 예전 Leaf_A/B/C
    root = empty("GinkgoTree", (0, 0, 0))
    parts = [(cyl("Trunk", 0.16, 0.09, 2.4, (0, 0, 1.2), bark, None, 6), None),
             (rod("Branch_A", (0, 0, 1.6), (0.45, 0.2, 2.3), 0.05, bark), None),
             (rod("Branch_B", (0, 0, 1.8), (-0.4, -0.15, 2.5), 0.045, bark), None)]
    # 은행나무 특유의 위로 좁아지는 원뿔형 수관
    blobs = [((0, 0, 2.5), 0.85), ((0.35, 0.15, 2.45), 0.55), ((-0.3, -0.2, 2.6), 0.55),
             ((0, 0, 3.15), 0.65), ((0.1, -0.05, 3.7), 0.42)]
    for i, (p, r) in enumerate(blobs):
        parts.append((ico(f"Leaves_{i}", r, p, leaf, None, 1, jitter=0.18, seed=i, scale=(1, 1, 0.9)), leaf_colors[i % 3]))
    join_painted("GinkgoTree_Mesh", parts, root)
    export("GinkgoTree.glb")


def build_fruit():
    reset("GinkgoFruit")
    fruit = mat("Fruit", (0.95, 0.72, 0.18), 0.6)
    stem = mat("Stem", (0.4, 0.3, 0.15))
    root = empty("GinkgoFruit", (0, 0, 0))
    ico("Fruit", 0.11, (0, 0, 0.09), fruit, root, 1, jitter=0.08, seed=3, scale=(1, 1, 0.85))
    cyl("Stem", 0.012, 0.008, 0.06, (0, 0, 0.2), stem, root, 4)
    export("GinkgoFruit.glb")


def build_kindergarten():
    reset("Kindergarten")
    # 실제 모습(사용자 거리뷰 사진): 아파트 앞 평지붕 2층 — 적갈색 패널 + 베이지 석재 + 초록 유리 띠, 1층 큰 유리창·빨간 차양
    panel = mat("Panel", (0.62, 0.27, 0.18))
    stone = mat("Stone", (0.85, 0.8, 0.7))
    greeng = mat("GreenGlass", (0.45, 0.78, 0.5))
    glass = mat("Glass", (0.25, 0.36, 0.42))
    awn = mat("Awning", (0.78, 0.12, 0.12))
    door = mat("Door", (0.55, 0.35, 0.2))
    frame = mat("Frame", WHITE)
    sun = mat("Sun", (1.0, 0.75, 0.15))
    pinkm = mat("Pink", (1.0, 0.45, 0.5))
    bluem = mat("Blue", (0.4, 0.7, 1.0))
    green = mat("Green", (0.45, 0.8, 0.45))
    board = mat("Board", (1.0, 0.96, 0.88))

    root = empty("Kindergarten", (0, 0, 0))
    # 건물 (원점 기준 앞쪽 y=+10), 앞면 y = front
    bx, by = -1.5, 10.0
    box("Building", (9.0, 7.0, 7.0), (bx, by, 3.5), panel, root)
    box("Base", (9.3, 7.3, 0.3), (bx, by, 0.15), stone, root)
    box("RoofSlab", (9.4, 7.4, 0.35), (bx, by, 7.15), stone, root)
    front = by - 3.52
    for i, x in enumerate((bx - 4.3, bx + 4.3)):  # 베이지 석재 모서리 기둥
        box(f"StoneCol_{i}", (0.6, 0.25, 7.0), (x, front - 0.05, 3.5), stone, root)
    box("StoneBand", (9.2, 0.2, 0.5), (bx, front - 0.05, 3.4), stone, root)          # 1·2층 사이 띠
    box("GreenStrip", (1.2, 0.15, 6.0), (bx + 2.6, front - 0.06, 3.6), greeng, root)  # 초록 유리 세로 띠
    # 1층 큰 유리창 + 문 + 빨간 차양
    for i, x in enumerate((bx - 2.6, bx - 0.6)):
        box(f"ShopWin_{i}", (1.7, 0.1, 1.8), (x, front - 0.03, 1.5), glass, root)
    box("Door", (1.4, 0.1, 2.3), (bx + 1.0, front - 0.03, 1.3), door, root)
    box("DoorFrame", (1.7, 0.08, 2.5), (bx + 1.0, front + 0.0, 1.35), frame, root)
    a = box("Awning", (3.2, 1.1, 0.1), (bx + 1.0, front - 0.55, 2.75), awn, root)
    a.rotation_euler = (math.radians(15), 0, 0)  # 바깥(−Y) 끝이 낮게
    # 2층 창 (가로로 긴 창 두 개)
    for i, x in enumerate((bx - 2.2, bx + 0.4)):
        box(f"Win2_{i}", (2.2, 0.1, 1.3), (x, front - 0.03, 5.1), glass, root)
        box(f"Win2Frame_{i}", (2.4, 0.08, 1.5), (x, front + 0.0, 5.1), frame, root)
    uvsphere("Knob", 0.06, (bx + 1.5, front - 0.09, 1.25), sun, root, 6, 4)
    # 미끄럼틀 + 화단
    box("SlideTower", (0.8, 0.8, 1.6), (1.8, 4.5, 0.8), bluem, root)
    s = box("Slide", (0.6, 2.3, 0.1), (1.8, 3.3, 0.85), pinkm, root)
    s.rotation_euler = (math.radians(40), 0, 0)
    for i, x in enumerate((-5.2, -3.9, 0.9, 2.4)):
        box(f"Planter_{i}", (1.0, 0.5, 0.4), (x, front - 0.5, 0.2), door, root)
        for j in range(3):
            ico(f"Flower_{i}_{j}", 0.13, (x - 0.3 + j * 0.3, front - 0.5, 0.48),
                [pinkm, sun, bluem][j], root, 1)
        ico(f"Bush_{i}", 0.3, (x, front - 0.5, 0.42), green, root, 1, jitter=0.15, seed=i)
    # 도착 게이트 (원점 앞 y=+1.6), 간판 글자는 Godot Label3D
    gy = 1.6
    for x, m in ((-2.8, pinkm), (2.8, bluem)):
        cyl(f"GatePost_{x}", 0.15, 0.15, 3.0, (x, gy, 1.5), m, root, 8)
        uvsphere(f"GateBall_{x}", 0.25, (x, gy, 3.1), sun, root, 8, 5)
    box("GateBoard", (6.0, 0.2, 0.7), (0, gy, 3.0), board, root)
    export("Kindergarten.glb")


def build_traffic_light():
    """보행 신호등. 노드 Red/Green = 램프(Godot에서 색 토글), 원점 = 기둥 바닥, 앞 = +Y(Godot −Z)."""
    reset("TrafficLight")
    pole = mat("Pole", (0.35, 0.37, 0.40), 0.6)
    housing = mat("Housing", (0.12, 0.12, 0.13), 0.7)
    red = mat("LampRed", (0.25, 0.05, 0.05), 0.4)
    green = mat("LampGreen", (0.05, 0.22, 0.10), 0.4)
    root = empty("TrafficLight", (0, 0, 0))
    cyl("Pole", 0.06, 0.06, 3.0, (0, 0, 1.5), pole, root, 8)
    box("Box", (0.38, 0.22, 0.85), (0, 0.08, 2.55), housing, root)
    cyl("Red", 0.12, 0.12, 0.04, (0, 0.2, 2.75), red, root, 12, rot=(90, 0, 0))
    cyl("Green", 0.12, 0.12, 0.04, (0, 0.2, 2.35), green, root, 12, rot=(90, 0, 0))
    export("TrafficLight.glb")


def build_street_lamp():
    reset("StreetLamp")
    pole = mat("Pole", (0.35, 0.37, 0.40), 0.6)
    lamp = mat("LampHead", (0.95, 0.93, 0.80), 0.3)
    root = empty("StreetLamp", (0, 0, 0))
    cyl("Pole", 0.08, 0.05, 6.0, (0, 0, 3.0), pole, root, 8)
    rod("Arm", (0, 0, 5.8), (0, 1.1, 6.0), 0.04, pole, root)
    box("Head", (0.25, 0.5, 0.12), (0, 1.25, 5.95), lamp, root)
    export("StreetLamp.glb")


def build_street_tree():
    reset("StreetTree")
    bark = mat("Bark", (0.40, 0.30, 0.22))
    leaves = [mat("Leaf_G1", (0.30, 0.52, 0.22)), mat("Leaf_G2", (0.36, 0.58, 0.26))]
    root = empty("StreetTree", (0, 0, 0))
    cyl("Trunk", 0.15, 0.10, 2.6, (0, 0, 1.3), bark, root, 6)
    for i, (p, r) in enumerate([((0, 0, 3.2), 1.1), ((0.5, 0.2, 3.0), 0.7), ((-0.4, -0.3, 3.4), 0.7)]):
        ico(f"Leaves_{i}", r, p, leaves[i % 2], root, 1, jitter=0.15, seed=10 + i)
    export("StreetTree.glb")


BUILDERS = {
    "Dad": lambda: build_dad(), "Stroller": lambda: build_stroller(), "Daughter": lambda: build_daughter(),
    "GinkgoTree": lambda: build_tree(), "GinkgoFruit": lambda: build_fruit(),
    "Kindergarten": lambda: build_kindergarten(), "TrafficLight": lambda: build_traffic_light(),
    "StreetLamp": lambda: build_street_lamp(), "StreetTree": lambda: build_street_tree(),
}

if __name__ == "__main__":
    # -- OUT_DIR [이름 ...]: 이름을 주면 그 에셋만 만든다
    names = sys.argv[sys.argv.index("--") + 2:] if "--" in sys.argv else []
    for name in names or list(BUILDERS):
        BUILDERS[name]()
    print("ALL ASSETS DONE")

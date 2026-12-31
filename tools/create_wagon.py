"""Create the original Roadward touring wagon locally with Blender 5.1.

    blender -b --factory-startup --python-exit-code 1 --python tools/create_wagon.py

Pass -- final hero rear profile face panel stereo after the script name to also render the
studio cameras. Edit the resulting .blend in Blender and run export_wagon.py
to update the GLB. This recipe refuses to overwrite an existing local scene.
All dimensions use Godot metres (Y up, -Z forward) until converted by P().
"""

import math
import sys
from math import cos, pi, sin, sqrt, tau
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "art/blender/vehicle/wagon.blend"
if not bpy.app.background:
    raise RuntimeError("Run via blender --background --factory-startup --python tools/create_wagon.py")
if SOURCE.exists():
    raise FileExistsError(f"Local project {SOURCE} exists. Keep it safe and use tools/export_wagon.py.")
SOURCE.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.name = "Дальняя дорога  ·  107"
sc.unit_settings.system = "METRIC"
sc.unit_settings.length_unit = "METERS"


def P(p):
    return Vector((p[0], -p[2], p[1]))


def tint(h):
    if not isinstance(h, str):
        return h

    def srgb(v):
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4

    return tuple(srgb(v / 255.0) for v in bytes.fromhex(h)) + (1.0,)


def rgb(name, h, m=0, r=0.65, slot="", alpha=1.0):
    mat = bpy.data.materials.new(name)
    node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    color = tint(h)
    node.inputs["Base Color"].default_value = color
    node.inputs["Metallic"].default_value = m
    node.inputs["Roughness"].default_value = r
    node.inputs["Alpha"].default_value = alpha
    if slot in ("Lamp", "RearLens", "Reflector"):
        node.inputs["Emission Color"].default_value = color
        node.inputs["Emission Strength"].default_value = 0.21 if slot == "Lamp" else 0.06
    if slot == "Paint":
        node.inputs["Coat Weight"].default_value = 0.32
        node.inputs["Coat Roughness"].default_value = 0.19
    mat.diffuse_color = (*color[:3], alpha)
    mat.metallic = m
    mat.roughness = r
    if slot:
        mat["finish"] = slot
    return mat


paint = rgb("Эмаль  /  Тайга", "447f76", 0.23, 0.29, "Paint")
cream = rgb("Эмаль  /  Слоновая кость", "eaddbc", 0.09, 0.32)
line = rgb("Полоса  /  Шампань", "f0d7a2", 0.15, 0.42)
black = rgb("Графит", "20272a", 0.20, 0.50)
rubber = rgb("Резина", "1b2022", 0, 0.82)
black2 = rgb("Резина  /  Воротник", "2b3031", 0, 0.72)
tire = rgb("Каучук", "26292a", 0, 0.88)
sole = rgb("Протектор", "303334", 0, 0.79)
iron = rgb("Сталь  /  Оксид", "444849", 0.52, 0.5)
alloy = rgb("Сталь  /  Матовая", "9b9e97", 0.66, 0.35)
chrome = rgb("Хром  /  Окантовки", "d5d9d5", 0.76, 0.23)
nickel = rgb("Никель  /  Патина", "a4b2ad", 0.54, 0.38)
inter = rgb("Салон  /  Графит", "343b38", 0.03, 0.82)
matting = rgb("Салон  /  Петлевой ковёр", "4a4540", 0, 0.90)
seat = rgb("Салон  /  Коньячная кожа", "965130", 0, 0.52)
bolster = rgb("Салон  /  Табачный кант", "623a29", 0, 0.56)
fabric = rgb("Салон  /  Песочная рогожка", "c7905c", 0, 0.83)
piping = rgb("Салон  /  Светлый рант", "e8bc83", 0, 0.65)
wood = rgb("Орех", "784529", 0.04, 0.45)
stitch = rgb("Шов", "b67a46", 0, 0.80)
pane = rgb("Стекло  /  Дымчатое", "436664", 0.03, 0.19, "Window", 0.28)
spec = rgb("Зеркальное стекло", "92afae", 0.76, 0.18)
lamp = rgb("Фара  /  Фактурное стекло", "ffedba", 0.16, 0.22, "Lamp")
white = rgb("Светлый рассеиватель", "eee9d9", 0.23, 0.26)
lens = rgb("Рифление", "d3bb89", 0.38, 0.29)
orang = rgb("Янтарь  /  Поворотник", "f58828", 0.16, 0.26, "Reflector")
red = rgb("Рубин  /  Габарит", "c42c23", 0.14, 0.28, "RearLens")
red2 = rgb("Бордовый  /  Катафот", "771b17", 0.21, 0.36)
plate = rgb("Номерная пластина", "f1e6cc", 0.06, 0.39)
ink = rgb("Литеры", "202b2a", 0.21, 0.42)
badge = rgb("Эмаль  /  Клуб", "164c4a", 0.31, 0.34)
gold = rgb("Латунь", "dc9b3b", 0.59, 0.32)
leather = rgb("Фибр  /  Терракота", "a64925", 0.03, 0.59)
caramel = rgb("Фибр  /  Песочный", "c76835", 0.02, 0.52)
strap = rgb("Ременная кожа", "472d21", 0, 0.57)
canvas = rgb("Брезент  /  Песок", "b2a577", 0, 0.89)
blue = rgb("Ткань  /  Морская волна", "256763", 0, 0.87)
sky = rgb("Небо  /  Наклейка", "74b4b1", 0, 0.79)
ice = rgb("Снег", "faf0cd", 0, 0.72)
ochre = rgb("Восход", "f8ad46", 0, 0.5)


def coll(name, parent=None):
    c = bpy.data.collections.new(name)
    (parent if parent else sc.collection).children.link(c)
    return c


rig = coll("00   •   Узлы и оси")
body = coll("01   •   Кузов")
endcaps = coll("02   •   Оптика и бамперы")
doors = coll("03   •   Двери и проёмы")
metal = coll("04   •   Силовой агрегат")
interior = coll("05   •   Обивка и кресла")
wheels = coll("06   •   Колёса")
travel = coll("07   •   Верхний багажник")
extras = coll("08   •   Макеты игровых элементов")
studio = coll("09   •   Студия  (F12)")


def anchor(name, at=(0, 0, 0), parent=None, col=rig, axis=False):
    a = bpy.data.objects.new(name, None)
    a.empty_display_type = "PLAIN_AXES"
    a.empty_display_size = 0.095 if not axis else 0.034
    col.objects.link(a)
    a.parent = parent
    a.location = P(at) - (P((0, 0, 0)) if not parent else parent.matrix_world.translation)
    bpy.context.view_layer.update()
    a["pivot"] = True
    return a


base = anchor("Frame")
base["model"] = "107  •  Северная серия"
base["note"] = (
    "Вперёд по +Y. Узлы с именами латиницей используются в игре. Запекание из корня проекта через tools/export_wagon.py."
)


def group(collection, node=base):
    global bucket, frame
    bucket, frame = collection, node


group(body)


def make(label, vs, fs, material, bevel=0, steps=1, center=None, smooth=False, correct=True, mats=None):
    center = Vector(center) if center is not None else sum((Vector(v) for v in vs), Vector()) / len(vs)
    mesh = bpy.data.meshes.new(label)
    mesh.from_pydata([P(v) - P(center) for v in vs], [], fs)
    mesh.update()
    if correct:
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
    obj = bpy.data.objects.new(label, mesh)
    bucket.objects.link(obj)
    obj.parent = frame
    obj.location = P(center) - frame.matrix_world.translation
    mesh.materials.append(material)
    if mats:
        for i, m in mats.items():
            idx = mesh.materials.find(m.name)
            if idx < 0:
                idx = len(mesh.materials)
                mesh.materials.append(m)
            mesh.polygons[i].material_index = idx
    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True
        if smooth != "all":
            mesh.set_sharp_from_angle(angle=math.radians(38))
    if bevel:
        mod = obj.modifiers.new("Штамповка", "BEVEL")
        mod.width = bevel
        mod.segments = steps
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(27)
        mod.harden_normals = True
        mod.use_clamp_overlap = True
        normals = obj.modifiers.new("Плоскости", "WEIGHTED_NORMAL")
        normals.keep_sharp = True
    if bucket == extras:
        obj["preview"] = True
    return obj


def strip(label, rings, mat, bevel=0, steps=1, closed=False, smooth=False, colors=None, **kw):
    vs = [v for poly in rings for v in poly]
    n = len(rings[0])
    assert all(len(r) == n for r in rings)
    fs = []
    ma = {}
    for i in range(len(rings) - (0 if closed else 1)):
        j = (i + 1) % len(rings)
        for k in range(n):
            l = (k + 1) % n
            if colors and i in colors:
                ma[len(fs)] = colors[i]
            fs.append([i * n + k, i * n + l, j * n + l, j * n + k])
    if not closed:
        fs += [list(range(n - 1, -1, -1)), list(range(len(vs) - n, len(vs)))]
    return make(label, vs, fs, mat, bevel, steps, smooth=smooth, mats=ma, **kw)


def box(label, p, size, m, b=0, k=1, rot=(0, 0, 0), axes=None):
    mat = axes if axes is not None else Euler(rot, "XYZ").to_matrix()
    x, y, z = [i * 0.5 for i in size]
    assert min(x, y, z) > 0, (label, size)
    rings = [
        [Vector(p) + mat @ Vector((i, j, h)) for i, j in [(-x, -y), (x, -y), (x, y), (-x, y)]]
        for h in [-z, z]
    ]
    return strip(label, rings, m, b, k, center=p)


def axis(d):
    v = Vector(d).normalized()
    a = Vector((0, 0, 1)) if abs(v.z) < 0.85 else Vector((0, 1, 0))
    u = a.cross(v).normalized()
    return u, v.cross(u), v


def rod(name, a, b, w, m, bev=0, dep=None):
    u, v, d = axis(Vector(b) - Vector(a))
    return box(
        name,
        (Vector(a) + Vector(b)) * 0.5,
        (w, dep or w, (Vector(b) - Vector(a)).length),
        m,
        bev,
        1,
        axes=Matrix((u, v, d)).transposed(),
    )


def turn(name, p, along, profile, m, N=24, closed=False, smooth=True, colors=None, phase=0):
    u, v, d = axis(along)
    return strip(
        name,
        [
            [
                Vector(p) + d * at + (u * cos(tau * i / N + phase) + v * sin(tau * i / N + phase)) * rad
                for i in range(N)
            ]
            for at, rad in profile
        ],
        m,
        closed=closed,
        smooth=smooth,
        colors=colors,
        center=p,
    )


def disk(name, p, d, r, h, m, n=24, round=0):
    profile = [(-h / 2, r), (h / 2, r)]
    if round > 0:
        profile = [(-h / 2, r - round), (-h / 2 + round, r), (h / 2 - round, r), (h / 2, r - round)]
    return turn(name, p, d, profile, m, n)


def pipe(name, a, b, r, m, n=10):
    return disk(
        name, (Vector(a) + Vector(b)) * 0.5, Vector(b) - Vector(a), r, (Vector(b) - Vector(a)).length, m, n
    )


def tube(name, points, r, m, n=8, closed=False):
    pp = [Vector(pt) for pt in points]
    rings = []
    u = None
    for i, pt in enumerate(pp):
        tang = (
            pp[(i + 1) % len(pp)] - pp[i - 1] if closed else pp[min(i + 1, len(pp) - 1)] - pp[max(i - 1, 0)]
        )
        d = tang.normalized()
        if u is None:
            u, v, d = axis(tang)
        v = d.cross(u).normalized()
        u = v.cross(d).normalized()
        rings.append([pt + (u * cos(tau * j / n) + v * sin(tau * j / n)) * r for j in range(n)])
    return strip(name, rings, m, closed=closed, smooth=True)


def patch(label, pts, depth, m, b=0, k=1):
    return strip(label, [pts, [Vector(p) + Vector(depth) for p in pts]], m, b, k)


def arch(a, angle, r=0.474):
    return (a + r * cos(angle), 0.437 + r * sin(angle))


def polyxz(name, poly, y1, y2, m, b=0, k=1):
    return patch(name, [(x, y1, z) for x, z in poly], (0, y2 - y1, 0), m, b, k)


def sidepanel(name, s, outline, x, width, m, b=0, k=1):
    return patch(
        name, [(s * (x(y, z) if callable(x) else x), y, z) for z, y in outline], (-s * width, 0, 0), m, b, k
    )


def cabin(y, z=0):
    return 0.938 - (y - 1.10) * 0.150


def tail(y):
    return 2.052 - (y - 1.10) * 0.31


def windshield(y):
    return -1.146 + (y - 1.13) * 0.30


def sp(p, s=1):
    return [(s * cabin(y), y, z) for z, y in p]


def rounded(x, y, w, h, r=0.02, n=3):
    return [
        (
            x + sx * (w / 2 - r) + r * cos((j + i / n) * pi / 2),
            y + sy * (h / 2 - r) + r * sin((j + i / n) * pi / 2),
        )
        for j, (sx, sy) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)])
        for i in range(n + 1)
    ]


def flat(name, p, wh, r, d, m, n=3):
    x, y, z = p
    return patch(name, [(a, b, z) for a, b in rounded(x, y, *wh, r, n)], (0, 0, d), m)


def pancake(name, p, w, h, r, depth, m):
    x, y, z = p
    return polyxz(name, rounded(x, z, w, h, r), y, y + depth, m)


X = (1, 0, 0)
Y = (0, 1, 0)
Z = (0, 0, 1)
N = (0, 0, -1)
HOOD = (0, 1.116, -1.053)
GATE = (0, 1.793, 1.829)
bonnet = anchor("Hood", HOOD, base)
gate = anchor("Tailgate", GATE, base)
cap = anchor("FuelCap", (-0.995, 0.962, 1.76), base)
hinges = [
    anchor("Door" + str(i), ((1 if i % 2 else -1) * 0.925, 0, (-0.897 if i < 2 else 0.254)), base)
    for i in range(4)
]
wheelpivots = [
    anchor("Wheel" + str(i), ((1 if i > 1 else -1) * 0.94, 0.39, (-1.37 if i % 2 == 0 else 1.33)), base)
    for i in range(4)
]
bpy.context.view_layer.update()

# Chassis, pressed fenders and doors
port = ["Л", "П"]
group(coll("Лонжероны и пол", body))
box("Поддон", (0, 0.439, 0.018), (1.528, 0.116, 3.994), black, 0.044, 2)
box("Пол салона", (0, 0.518, 0.127), (1.74, 0.070, 2.1), matting, 0.031, 2)
box("Перегородка моторного отсека", (0, 0.779, -0.943), (1.668, 0.58, 0.101), inter, 0.046, 2)
box("Задняя перегородка", (0, 0.724, 1.348), (1.616, 0.5, 0.136), inter, 0.027)
box("Полка багажника", (0, 0.767, 1.702), (1.475, 0.081, 0.692), inter, 0.026)
box("Ковёр багажника", (0, 0.827, 1.687), (1.386, 0.04, 0.605), matting, 0.016)
for i in [-1, 1]:
    box("Лонжерон", (i * 0.57, 0.345, 0), (0.108, 0.105, 3.95), iron, 0.015)
    for axle in [-1.37, 1.33]:
        disk("Полуось", (i * 0.45, 0.393, axle), X, 0.067, 0.9, iron, 10)
        box("Локер", (i * 0.739, 0.682, axle), (0.107, 0.503, 0.995), rubber, 0.048, 2)
    box("Порог", (i * 0.909, 0.479, -0.024), (0.131, 0.152, 1.91), paint, 0.021, 2)
    box("Накладка порога", (i * 0.988, 0.465, -0.025), (0.04, 0.077, 1.73), black2, 0.012)
    box("Светлый кант", (i * 1.011, 0.486, -0.025), (0.011, 0.013, 1.719), nickel, 0.003)
    box("Порог проёма", (i * 0.9, 0.553, -0.023), (0.083, 0.012, 1.80), alloy, 0.004)
    for q in range(2):
        box("Накатка", (i * (0.89 + q * 0.022), 0.562, -0.023), (0.007, 0.005, 1.728), black)
    box("Лонжерон моторного отсека", (i * 0.741, 0.924, -1.538), (0.138, 0.134, 1.028), paint, 0.023)
    box("Задняя внутренняя арка", (i * 0.734, 0.763, 1.534), (0.144, 0.397, 0.81), black2, 0.045, 2)
for i in range(-4, 5):
    box("Багажные рейки", (i * 0.143, 0.85, 1.7), (0.021, 0.012, 0.51), iron, 0.004)
# Removable wooden cargo shelf at the height of the in-game storage grid.
group(coll("Багажная полка", interior))
for s in [-1, 1]:
    box("Кронштейн полки", (s * 0.638, 1.004, 1.692), (0.042, 0.323, 0.461), iron, 0.009)
    box("Опорная рама", (s * 0.629, 1.148, 1.726), (0.061, 0.053, 0.541), alloy, 0.008)
box("Полка для груза", (0, 1.174, 1.704), (1.322, 0.043, 0.553), wood, 0.012)
box("Ворсовая обивка", (0, 1.197, 1.703), (1.269, 0.011, 0.516), matting, 0.003)
box("Окантовка полки", (0, 1.173, 1.982), (1.322, 0.023, 0.008), nickel)
for s in [-1, 1]:
    for j in range(3):
        box("Направляющая полки", (s * (0.17 + 0.197 * j), 1.204, 1.705), (0.012, 0.006, 0.492), rubber)
group(body)
box("Обшивка задней панели", (0, 0.593, 1.976), (1.825, 0.405, 0.165), paint, 0.035, 2)
box("Уплотнитель погрузочной кромки", (0, 0.772, 2.044), (1.414, 0.065, 0.09), rubber, 0.014)
box("Защита порога багажника", (0, 0.81, 2.022), (1.412, 0.011, 0.078), alloy, 0.004)
box("Нижняя юбка", (0, 0.445, -1.959), (1.82, 0.16, 0.17), paint, 0.038, 2)
for end in (-1, 1):
    for s in (-1, 1):
        polyxz(
            "Поворот фартука",
            [
                (s * 0.69, end * 1.859),
                (s * 0.976, end * 1.859),
                (s * 0.976, end * 1.981),
                (s * 0.905, end * 2.065),
                (s * 0.69, end * 2.072),
            ],
            0.424,
            1.059,
            paint,
            0.018,
            2,
        )
        box("Уголок", (s * 0.921, 0.416, end * 1.947), (0.107, 0.061, 0.215), rubber, 0.017)


def seam(s, y, z0, z1):
    if z1 - z0 < 0.04:
        return
    box("Кант тёмный", (s * 0.984, y, (z0 + z1) / 2), (0.013, 0.041, z1 - z0), black, 0.004)
    box("Молдинг", (s * 0.993, y + 0.002, (z0 + z1) / 2), (0.012, 0.029, z1 - z0 - 0.003), line, 0.003)
    box("Гребень", (s * 1.0001, y + 0.012, (z0 + z1) / 2), (0.004, 0.006, z1 - z0 - 0.004), chrome)
    box("Золотая нить", (s * 0.981, y + 0.038, (z0 + z1) / 2), (0.004, 0.007, z1 - z0 - 0.005), line)


def panel(s, label, z0, z1, under, front=False, rear=False, static=False):
    # The lower boundary runs from nose to tail.
    poly = [(z0, 1.031)] + under + [(z1, 1.031)]
    sidepanel(label, s, poly, 0.978, 0.094, paint, 0.005, 2)
    shoulder = [
        (0.883, 1.014),
        (0.978, 1.014),
        (0.978, 1.032),
        (0.968, 1.071),
        (0.944, 1.113),
        (0.883, 1.112),
    ]
    strip("Плечо  /  " + label, [[(s * x, y, z) for x, y in shoulder] for z in [z0, z1]], paint, 0.004)
    if s < 0 and z1 > 1.82:
        seam(s, 0.965, z0, 1.744)
        seam(s, 0.965, 1.926, z1)
    else:
        seam(s, 0.965, z0, z1)
    if not static:
        # Projected dirt is attached to these outer flat panels in the runtime.
        h = 0.574
        lower = [(z, y + 0.040) for z, y in under]
        lower[0] = (lower[0][0], max(lower[0][1], h))
        sidepanel("Карта двери", s, [(z0, 1.043)] + lower + [(z1, 1.043)], 0.887, 0.042, bolster, 0.008)
        sidepanel(
            "Рельеф вставки",
            s,
            [(z0 + 0.025, 1.015)]
            + [(max(z0 + 0.026, min(z1 - 0.024, z)), max(0.69, y + 0.035)) for z, y in under]
            + [(z1 - 0.025, 1.015)],
            0.846,
            0.009,
            seat,
            0.003,
        )
        box(
            "Кромка двери", (s * 0.88, 1.084, (z0 + z1) / 2), (0.114, 0.077, z1 - z0 - 0.012), inter, 0.011, 2
        )
        box("Тонкий кант", (s * 0.816, 1.082, (z0 + z1) / 2), (0.007, 0.01, z1 - z0 - 0.037), nickel, 0.002)
        mid = (z0 + z1) * 0.5
        zz = mid - (0.094 if rear else 0)
        box("Подлокотник", (s * 0.795, 0.954, zz), (0.097, 0.058, 0.357), bolster, 0.023, 2)
        box("Мягкая накладка", (s * 0.795, 0.985, zz), (0.096, 0.02, 0.351), seat, 0.008, 2)
        box("Хромированная ручка", (s * 0.813, 1.04, mid - 0.225), (0.053, 0.018, 0.104), chrome, 0.006)
        disk("Ось стеклоподъёмника", (s * 0.829, 0.856, mid - 0.225), X, 0.036, 0.031, black, 14)
        rod(
            "Ручка стеклоподъёмника",
            (s * 0.804, 0.856, mid - 0.225),
            (s * 0.804, 0.887, mid - 0.332),
            0.018,
            alloy,
            0.004,
        )
        disk("Грибок", (s * 0.784, 0.887, mid - 0.332), X, 0.021, 0.051, inter, 12, 0.006)
        pz = z1 - 0.185
        box("Выемка ручки", (s * 0.98, 1.037, pz), (0.015, 0.056, 0.182), black, 0.007, 2)
        for q in [-1, 1]:
            box("Лапка", (s * 0.998, 1.049, pz + q * 0.071), (0.033, 0.023, 0.02), alloy, 0.004)
        box("Ручка двери", (s * 1.015, 1.048, pz), (0.024, 0.024, 0.165), chrome, 0.008, 2)
        if front:
            disk("Личинка", (s * 0.989, 1.027, pz + 0.119), X, 0.015, 0.021, chrome, 12)
            box("Скважина", (s * 1.001, 1.027, pz + 0.119), (0.005, 0.016, 0.004), black)
        anchor("Handle" + str(hinges.index(frame)), (s * 1.02, 1.04, pz), frame, axis=True)
        anchor("Crank" + str(hinges.index(frame)), (s * 0.789, 0.887, mid - 0.332), frame, axis=True)


def rail(name, poly, m, thick, width=None, closed=False):
    for p, q in zip(poly, poly[1:] + ([poly[0]] if closed else [])):
        rod(name, p, q, thick, m, thick * 0.10, width)


for j, s in enumerate((-1, 1)):
    fl = port[j]
    group(coll("Крылья  •  " + fl, body))
    fa, ra = -1.37, 1.33
    aft = [arch(ra, k * pi / 18) for k in range(18, -1, -1)]
    fwd = [arch(fa, k * pi / 18) for k in range(18, -1, -1)]
    split = aft[8][0]
    panel(
        s,
        "Крыло переднее",
        -1.998,
        -0.901,
        [(-1.998, 0.447), (-1.844, 0.437)] + fwd[1:-1] + [(-0.901, 0.52)],
        static=True,
    )
    panel(s, "Стойка", 0.204, 0.248, [(0.204, 0.501), (0.248, 0.501)], static=True)
    panel(
        s,
        "Крыло заднее",
        split + 0.006,
        2.002,
        [(split + 0.006, aft[8][1])] + aft[9:] + [(2.002, 0.437)],
        static=True,
    )
    for a in (fa, ra):
        # Curled flange, not a circle painted over the side of the car.
        rings = []
        for i in range(19):
            t = pi * i / 18
            flare = 1.0 - 0.19 * abs(cos(t))
            shape = [
                (0.769, 0.461),
                (0.98, 0.461),
                (0.98 + 0.086 * flare, 0.463),
                (0.98 + 0.086 * flare, 0.492),
                (0.98 + 0.020 * flare, 0.522),
                (0.969, 0.525),
                (0.969, 0.497),
                (0.769, 0.497),
            ]
            rings.append([(s * x, 0.437 + sin(t) * r, a + cos(t) * r) for x, r in shape])
        strip("Отбортовка арки", rings, paint)
        strip(
            "Резиновая кромка арки",
            [
                [
                    (s * x, 0.437 + sin(pi * i / 18) * r, a + cos(pi * i / 18) * r)
                    for x, r in [
                        (1.003, 0.453),
                        (1.067 - 0.018 * abs(cos(pi * i / 18)), 0.455),
                        (1.067 - 0.018 * abs(cos(pi * i / 18)), 0.468),
                        (1.003, 0.468),
                    ]
                ]
                for i in range(19)
            ],
            black,
        )
        strip(
            "Теневая часть арки",
            [
                [
                    (s * x, 0.431 + sin(pi * i / 18) * r, a + cos(pi * i / 18) * r)
                    for x, r in [(0.725, 0.454), (0.982, 0.454), (0.982, 0.467), (0.725, 0.467)]
                ]
                for i in range(19)
            ],
            rubber,
        )
        box(
            "Брызговик",
            (s * 0.937, 0.326, a + 0.494),
            (0.245, 0.341, 0.026),
            rubber,
            0.009,
            2,
            rot=(0.113, 0, 0),
        )
        box("Скоба брызговика", (s * 0.937, 0.435, a + 0.522), (0.224, 0.028, 0.018), alloy, 0.005)
    box(
        "Швеллер стойки",
        (s * 0.875, 1.136, 0.225),
        (0.088, 1.302, 0.073),
        black,
        0.017,
        2,
        rot=(0, 0, s * 0.079),
    )
    box("Повторитель  /  Основание", (s * 0.991, 1.042, -1.83), (0.023, 0.055, 0.116), black, 0.009)
    box("Повторитель", (s * 1.006, 1.042, -1.83), (0.019, 0.043, 0.097), orang, 0.009, 2)
    for rear in (False, True):
        i = j + 2 * int(rear)
        group(coll(("Задняя" if rear else "Передняя") + "  •  " + fl, doors), hinges[i])
        start = 0.259 if rear else -0.891
        stop = split - 0.005 if rear else 0.195
        under = (
            [(start, 0.566), (0.874, 0.566)] + aft[2:8] + [(stop, aft[8][1])]
            if rear
            else [(start, 0.566), (stop, 0.566)]
        )
        panel(s, "Полотно", start, stop, under, front=not rear, rear=rear)
        for gap, low in [(start + 0.001, 0.566), (stop - 0.001, under[-1][1])]:
            box("Стык панели", (s * 0.978, (low + 1.04) / 2, gap), (0.004, 1.04 - low, 0.006), black)
        z0 = start + 0.017
        z1 = stop - 0.017
        # Both front and rear side windows are independent roll-down panes.
        outline = [(z0, 1.117), (z1, 1.117), (z1, 1.737), (z0, 1.737)]
        sidepanel("Опускное стекло", s, outline, cabin, 0.007, pane)
        rail("Рамка двери", sp(outline, s), black2, 0.033, 0.036, True)
        box(
            "Бархотка",
            (s * 0.935, 1.117, (z0 + z1) * 0.5),
            (0.045, 0.037, stop - start - 0.004),
            black,
            0.006,
        )
        box(
            "Молдинг окна",
            (s * 0.96, 1.112, (z0 + z1) * 0.5),
            (0.016, 0.017, stop - start - 0.006),
            chrome,
            0.004,
        )
        for z in [z0, z1]:
            rod("Светлая кромка рамки", (s * 0.956, 1.133, z), (s * 0.866, 1.742, z), 0.012, chrome, 0.002)
        if rear:
            continue
        rod("Ножка зеркала", (s * 0.93, 1.122, -0.759), (s * 1.071, 1.207, -0.778), 0.038, black2, 0.006)
        box(
            "Чашка зеркала",
            (s * 1.099, 1.239, -0.815),
            (0.21, 0.135, 0.11),
            paint,
            0.043,
            3,
            rot=(0, -s * 0.19, 0),
        )
        box(
            "Обод зеркала",
            (s * 1.089, 1.239, -0.765),
            (0.207, 0.132, 0.029),
            rubber,
            0.013,
            2,
            rot=(0, -s * 0.19, 0),
        )
        box(
            "Зеркальное полотно",
            (s * 1.086, 1.24, -0.747),
            (0.174, 0.102, 0.016),
            spec,
            0.007,
            2,
            rot=(0, -s * 0.19, 0),
        )
    group(coll("Стойки и форточки  •  " + fl, body))
    for zb, zt, m, thick in [
        (-1.139, -0.955, cream, 0.077),
        (0.221, 0.22, cream, 0.051),
        (split, split + 0.002, cream, 0.057),
        (1.989, 1.788, cream, 0.134),
    ]:
        strip(
            "Стойка крыши",
            [
                [
                    (s * (cabin(y) + delta), y, z + dz)
                    for delta, dz in [
                        (-0.073, -thick / 2),
                        (0.005, -thick / 2),
                        (0.005, thick / 2),
                        (-0.073, thick / 2),
                    ]
                ]
                for y, z in [(1.094, zb), (1.8, zt)]
            ],
            m,
            0.008,
            2,
        )
    for points in [
        [(-1.093, 1.116), (-0.91, 1.116), (-0.91, 1.739), (-0.929, 1.739)],
        [(split + 0.03, 1.116), (1.936, 1.116), (1.733, 1.741), (split + 0.03, 1.741)],
    ]:
        sidepanel("Боковина", s, points, cabin, 0.008, pane)
        rail("Уплотнитель", sp(points, s), black, 0.031, 0.034, True)
        for p, q in zip(points, points[1:] + points[:1]):
            pipe(
                "Кант стекла",
                (s * (cabin(p[1]) + 0.018), p[1], p[0]),
                (s * (cabin(q[1]) + 0.018), q[1], q[0]),
                0.005,
                chrome,
                7,
            )
    if s < 0:
        box("Бензобак  /  Окантовка", (-0.985, 0.962, 1.835), (0.021, 0.157, 0.171), rubber, 0.01, 2)
group(coll("Горловина", body))
disk("Проставка горловины", (-0.999, 0.962, 1.835), X, 0.062, 0.015, iron, 22)
disk("Посадочное кольцо", (-1.006, 0.962, 1.835), X, 0.05, 0.01, alloy, 22)
disk("Заливная горловина", (-1.012, 0.962, 1.835), X, 0.036, 0.009, black, 22)
group(bucket, cap)
box("Дверца бака", (-1.024, 0.962, 1.835), (0.018, 0.144, 0.158), paint, 0.008, 2)
box("Кант дверцы", (-1.034, 0.967, 1.835), (0.007, 0.024, 0.155), line, 0.002)
box("Ухват", (-1.038, 0.933, 1.896), (0.008, 0.025, 0.014), chrome, 0.002)

# Roof shell with continuous rolled edges and glazing
group(coll("Крыша и водостоки", body))


def roof_section(z, w, base, bulge):
    return [
        (x * w, base + dy * bulge, z)
        for x, dy in [
            (-0.98, 0.021),
            (-1, 0.049),
            (-0.994, 0.067),
            (-0.942, 0.096),
            (-0.803, 0.115),
            (-0.49, 0.136),
            (0, 0.145),
            (0.49, 0.136),
            (0.803, 0.115),
            (0.942, 0.096),
            (0.994, 0.067),
            (1, 0.049),
            (0.98, 0.021),
            (0.902, 0.008),
            (0.65, 0.021),
            (0, 0.038),
            (-0.65, 0.021),
            (-0.902, 0.008),
        ]
    ]


strip(
    "Свод крыши",
    [
        roof_section(*section)
        for section in [
            (-1.017, 0.781, 1.744, 0.39),
            (-0.989, 0.84, 1.742, 0.6),
            (-0.918, 0.864, 1.738, 0.77),
            (-0.62, 0.867, 1.734, 0.96),
            (0.28, 0.867, 1.734, 1.0),
            (1.46, 0.863, 1.734, 0.966),
            (1.749, 0.855, 1.738, 0.801),
            (1.851, 0.828, 1.742, 0.675),
            (1.892, 0.787, 1.749, 0.423),
        ]
    ],
    cream,
)
for s in [-1, 1]:
    box("Водосток", (s * 0.876, 1.773, 0.423), (0.034, 0.033, 2.795), cream, 0.012, 2)
    box("Вставка водостока", (s * 0.894, 1.782, 0.43), (0.009, 0.014, 2.775), chrome, 0.004)
    box("Потолочный поручень", (s * 0.79, 1.729, 0.748), (0.026, 0.033, 0.24), bolster, 0.012, 2)
    for dz in [-0.11, 0.11]:
        rod("Держатель", (s * 0.79, 1.729, 0.748 + dz), (s * 0.805, 1.765, 0.748 + dz), 0.028, bolster, 0.005)
    box(
        "Солнцезащитный козырёк",
        (s * 0.435, 1.753, -0.814),
        (0.454, 0.026, 0.186),
        inter,
        0.011,
        2,
        (0.075, 0, 0),
    )


def screen(name, fn, w0, w1, y0, y1, normal):
    edge = [
        (-w0 + 0.035, y0),
        (w0 - 0.035, y0),
        (w0, y0 + 0.025),
        (w1, y1 - 0.025),
        (w1 - 0.031, y1),
        (-w1 + 0.031, y1),
        (-w1, y1 - 0.025),
        (-w0, y0 + 0.025),
    ]
    pts = [(x, y, fn(y)) for x, y in edge]
    patch(name, pts, (0, 0, -normal * 0.008), pane)
    tube("Широкая резинка  /  " + name, pts, 0.025, black, 8, True)
    tube("Кант  /  " + name, [(x, y, z + normal * 0.021) for x, y, z in pts], 0.006, chrome, 6, True)


group(coll("Стекло и жабо", body))
screen("Лобовое стекло", windshield, 0.903, 0.807, 1.128, 1.752, -1)
box("Короб воздухопритока", (0, 1.092, -1.052), (1.838, 0.096, 0.244), paint, 0.021, 2)
for s in [-1, 1]:
    box("Кожух щётки", (s * 0.477, 1.135, -1.152), (0.77, 0.03, 0.069), black2, 0.008)
    for i in range(10):
        box("Вентиляция", (s * (0.212 + i * 0.043), 1.152, -1.149), (0.017, 0.006, 0.05), iron)
group(coll("Капот", body), bonnet)


def nose(z, top, w):
    return [
        (w * x, top + d, z)
        for x, d in [
            (-1, -0.068),
            (-1, -0.037),
            (-0.975, -0.021),
            (-0.89, -0.013),
            (-0.421, -0.006),
            (-0.36, 0.009),
            (-0.32, 0.012),
            (0, 0.014),
            (0.32, 0.012),
            (0.36, 0.009),
            (0.421, -0.006),
            (0.89, -0.013),
            (0.975, -0.021),
            (1, -0.037),
            (1, -0.068),
            (0.9, -0.055),
            (0, -0.045),
            (-0.9, -0.055),
        ]
    ]


strip(
    "Капот  /  центральная выштамповка",
    [
        nose(*s)
        for s in [
            (-2.10, 1.074, 0.832),
            (-2.079, 1.114, 0.845),
            (-2.036, 1.13, 0.853),
            (-1.828, 1.146, 0.85),
            (-1.44, 1.161, 0.845),
            (-1.218, 1.162, 0.844),
            (-1.145, 1.159, 0.844),
        ]
    ],
    paint,
)
box("Изоляция", (0, 1.088, -1.591), (1.402, 0.028, 0.725), inter, 0.012, 2)
for s in [-1, 1]:
    rod("Косынка", (s * 0.71, 1.074, -1.206), (s * 0.048, 1.045, -1.971), 0.043, paint, 0.011)
    rod("Ребро жёсткости", (s * 0.747, 1.071, -1.19), (s * 0.747, 1.05, -1.971), 0.035, paint, 0.009)
    box("Ось петли", (s * 0.664, 1.094, -1.106), (0.069, 0.038, 0.176), iron, 0.009)
    disk("Форсунка омывателя", (s * 0.529, 1.158, -1.265), Y, 0.018, 0.02, black, 10)
box("Хромированная бровь", (0, 1.084, -2.111), (1.67, 0.022, 0.03), chrome, 0.008, 2)
anchor("Latch", (0, 1.054, -2.076), bonnet, axis=True)
group(coll("Обрамление проёма", body))
for s in [-1, 1]:
    box("Кромка крыла", (s * 0.895, 1.093, -1.587), (0.084, 0.047, 0.934), paint, 0.022, 2)
    box("Уплотнитель крыла", (s * 0.852, 1.076, -1.588), (0.023, 0.026, 0.89), black2, 0.006)
    p = [
        (s * x, y, tail(y) - 0.028) for x, y in [(0.716, 1.06), (0.943, 1.06), (0.825, 1.784), (0.707, 1.784)]
    ]
    patch("Угол задней стойки", p, (0, 0, -0.092), cream, 0.018, 2)
    box("Стойка фонаря", (s * 0.819, 0.927, 2.011), (0.211, 0.38, 0.119), paint, 0.023, 2)
    box("Облицовка багажника", (s * 0.76, 1.022, 1.753), (0.094, 0.316, 0.538), inter, 0.026)
group(coll("Пятая дверь", doors), gate)
# Gate sits on a real roof hinge. Its handle is also a target in the game.
screen("Заднее стекло", tail, 0.672, 0.669, 1.135, 1.726, 1)
for s in [-1, 1]:
    rod(
        "Рамка пятой двери",
        (s * 0.702, 1.093, tail(1.093) - 0.013),
        (s * 0.702, 1.769, tail(1.769) - 0.013),
        0.049,
        cream,
        0.008,
        0.066,
    )
    box("Верхняя петля", (s * 0.48, 1.774, 1.854), (0.092, 0.044, 0.123), alloy, 0.013, 2)
box("Рамка пятой двери", (0, 1.757, 1.831), (1.411, 0.064, 0.067), cream, 0.012, 2)
strip(
    "Панель пятой двери",
    [
        [(s * w, y, z) for s, z in [(-1, at - 0.096), (-1, at), (1, at), (1, at - 0.096)]]
        for w, y, at in [
            (0.669, 0.775, 2.068),
            (0.701, 0.801, 2.09),
            (0.701, 0.943, 2.095),
            (0.701, 1.061, 2.092),
            (0.699, 1.105, 2.069),
            (0.68, 1.133, 2.052),
        ]
    ],
    paint,
    0.005,
)
box("Карта крышки", (0, 0.954, 1.984), (1.285, 0.302, 0.038), inter, 0.015, 2)
box("Ручка изнутри", (0, 0.877, 1.95), (0.247, 0.028, 0.061), black, 0.009)
box("Широкая планка", (0, 1.059, 2.098), (1.378, 0.04, 0.031), chrome, 0.009, 2)
box("Утопленная ручка", (0, 1.032, 2.109), (0.497, 0.039, 0.036), rubber, 0.01, 2)
box("Открывание багажника", (0, 1.051, 2.128), (0.522, 0.032, 0.054), chrome, 0.011, 2)
for x in [-0.227, 0.227]:
    box("Подсветка", (x, 1.03, 2.134), (0.051, 0.014, 0.025), white, 0.004)
disk("Замок крышки", (0, 1.055, 2.157), Z, 0.012, 0.008, black, 12)
anchor("Lift", (0, 1.024, 2.117), gate, axis=True)


def tailpoint(x, y, shift):
    return (x, y, tail(y) + shift)


disk("Задний дворник  /  ось", tailpoint(0.431, 1.144, 0.033), Z, 0.04, 0.053, rubber, 14)
rod(
    "Задний дворник  /  поводок",
    tailpoint(0.43, 1.148, 0.063),
    tailpoint(0.042, 1.248, 0.064),
    0.021,
    iron,
    0.003,
)
rod(
    "Задний дворник  /  щётка",
    tailpoint(0.282, 1.241, 0.037),
    tailpoint(-0.291, 1.266, 0.037),
    0.022,
    rubber,
    0.003,
    0.026,
)
pipe("Прижим", tailpoint(0.042, 1.248, 0.036), tailpoint(0.042, 1.248, 0.069), 0.016, black, 8)
# opening towards the sides, isolated metal inner arch covers
group(coll("Внутренние панели", body))
for s in [-1, 1]:
    box("Облицовка проёма", (s * 0.705, 1.113, 1.622), (0.047, 0.154, 0.715), bolster, 0.012, 2)
    box("Окантовка проёма", (s * 0.684, 1.196, 1.622), (0.035, 0.024, 0.715), seat, 0.008, 2)
    box("Подлокотник багажника", (s * 0.752, 0.95, 1.774), (0.175, 0.115, 0.475), matting, 0.026, 2)

# Steel wheels: shaped sidewalls and recessed stamped dishes
for i in range(4):
    a = 1.33 if i % 2 else -1.37
    s = 1 if i > 1 else -1
    group(
        coll(("Заднее" if i % 2 else "Переднее") + "  •  " + ("Л" if s < 0 else "П"), wheels), wheelpivots[i]
    )
    p = (s * 0.94, 0.39, a)
    along = (s, 0, 0)

    def wc(offset, s=s, a=a):
        return (s * (0.94 + offset), 0.39, a)

    turn(
        "Шина",
        p,
        along,
        [
            (-0.086, 0.211),
            (-0.116, 0.271),
            (-0.119, 0.333),
            (-0.11, 0.365),
            (-0.091, 0.382),
            (-0.066, 0.389),
            (0.066, 0.389),
            (0.091, 0.382),
            (0.11, 0.365),
            (0.119, 0.333),
            (0.116, 0.271),
            (0.086, 0.211),
        ],
        tire,
        36,
        True,
        colors={3: sole, 4: sole, 5: sole, 6: sole, 7: sole},
    )
    for dx in [-0.04, 0.04]:
        turn(
            "Дренажная канавка",
            p,
            along,
            [(dx - 0.006, 0.3895), (dx + 0.006, 0.3895), (dx + 0.006, 0.383), (dx - 0.006, 0.383)],
            rubber,
            36,
            True,
        )
    # A shallow stamped tread with alternating shoulders; all in one mesh.
    grooves = []
    polys = []
    for t in range(32):
        angle = tau * t / 32
        for sign in (-1, 1):
            ids = []
            for x, r, da in [
                (0.008, 0.3897, 0.031),
                (0.068, 0.3897, -0.018),
                (0.098, 0.378, -0.019),
                (0.111, 0.364, -0.026),
            ]:
                q = angle + (0.089 if sign < 0 else 0) + da
                idx = len(grooves)
                for k in (-1, 1):
                    grooves.append(
                        (s * (0.94 + x * sign), 0.39 + r * sin(q + k * 0.012), a + r * cos(q + k * 0.012))
                    )
                if ids:
                    face = [ids[-1], ids[-1] + 1, idx + 1, idx]
                    polys.append(face if s * sign > 0 else face[::-1])
                ids.append(idx)
    make("Канавки плеча", grooves, polys, black, correct=False)
    for r, color, w in [
        (0.341, black, 0.003),
        (0.323, black2, 0.004),
        (0.302, alloy, 0.0033),
        (0.293, black, 0.002),
        (0.252, black, 0.004),
    ]:
        dx = 0.121 if r >= 0.29 else 0.111
        turn(
            "Кольцо на боковине",
            p,
            along,
            [(dx - 0.005, r - w), (dx, r - w), (dx, r + w), (dx - 0.005, r + w)],
            color,
            36,
            True,
        )
    turn(
        "Диск",
        p,
        along,
        [
            (-0.089, 0.204),
            (-0.064, 0.232),
            (0.096, 0.232),
            (0.116, 0.222),
            (0.12, 0.204),
            (0.087, 0.189),
            (0.076, 0.171),
            (0.094, 0.139),
            (0.113, 0.128),
            (0.113, 0.081),
            (0.059, 0.046),
            (-0.058, 0.046),
        ],
        cream,
        32,
        True,
        colors={1: iron, 2: alloy, 3: chrome, 4: alloy, 7: nickel},
    )
    disk("Тормозной барабан", wc(0.006), X, 0.19, 0.085, iron, 24, 0.009)
    for j in range(10):
        t = tau * j / 10
        x, y, z = wc(0.084)
        # small angular slots on the rim
        slot = []
        for k in range(8):
            b = t + 0.173 * cos(tau * k / 8)
            rad = 0.172 + 0.013 * sin(tau * k / 8)
            slot.append((x + s * (0.006 + abs(0.172 - rad) * 0.8), y + cos(b) * rad, z + sin(b) * rad))
        patch("Вентиляция диска", slot, (-s * 0.013, 0, 0), black2)
    for j in range(5):
        t = tau * j / 5
        disk("Болт", (s * 1.058, 0.39 + 0.112 * cos(t), a + 0.112 * sin(t)), X, 0.012, 0.02, iron, 6)
    turn(
        "Колпак",
        p,
        along,
        [(0.108, 0.099), (0.122, 0.102), (0.132, 0.093), (0.139, 0.063), (0.14, 0.042)],
        chrome,
        24,
        colors={0: black, 1: alloy, 3: nickel},
    )
    disk("Медальон", wc(0.142), X, 0.044, 0.008, badge, 18)
    disk("Заклёпка", wc(0.146), X, 0.019, 0.008, gold, 12)

# Grille, lamps, coachwork and plates
group(coll("Облицовка радиатора", endcaps))
for s in [-1, 1]:
    box("Оконцовка крыла", (s * 0.891, 1.062, -2.015), (0.145, 0.097, 0.129), paint, 0.025, 3)
    box("Отбортовка", (s * 0.913, 0.889, -2.008), (0.111, 0.439, 0.118), paint, 0.033, 2)
box("Фартук передка", (0, 0.618, -2.008), (1.835, 0.293, 0.156), paint, 0.041, 2)
box("Панель оптики", (0, 0.889, -2.021), (1.864, 0.376, 0.147), paint, 0.049, 3)
flat("Хромированная рама", (0, 0.886, -2.102), (1.746, 0.355), 0.094, 0.033, chrome, 5)
flat("Решётка радиатора", (0, 0.888, -2.115), (1.715, 0.323), 0.085, 0.024, black, 5)
flat("Радиатор", (0, 0.891, -2.124), (1.045, 0.286), 0.047, 0.015, rubber)
for x in range(-10, 11):
    box("Сетка", (x * 0.0467, 0.89, -2.132), (0.009, 0.279, 0.014), iron, 0.002)
for k in range(-3, 4):
    box("Ламель", (0, 0.889 + k * 0.039, -2.139), (0.999, 0.015, 0.031), nickel if k % 3 else chrome, 0.005)
for s in (-1, 1):
    box("Борт решётки", (s * 0.5, 0.891, -2.145), (0.017, 0.291, 0.018), chrome, 0.005)
    for k in range(-2, 3):
        box("Жабры", (s * 0.855, 0.91 + k * 0.034, -2.113), (0.043, 0.008, 0.01), alloy)
    box("Указатель поворота", (s * 0.736, 0.669, -2.091), (0.239, 0.081, 0.037), rubber, 0.015, 2)
    box("Окантовка указателя", (s * 0.736, 0.671, -2.109), (0.226, 0.069, 0.023), chrome, 0.009, 2)
    box("Передний поворотник", (s * 0.781, 0.672, -2.122), (0.127, 0.057, 0.024), orang, 0.009, 2)
    box("Габарит", (s * 0.67, 0.672, -2.121), (0.078, 0.057, 0.022), white, 0.008)
    for pos in range(3):
        box("Разводка", (s * (0.752 + pos * 0.033), 0.672, -2.135), (0.004, 0.052, 0.006), gold)
    # Large round sealed beams
    x = s * 0.669
    c = (x, 0.895, -2.103)
    turn(
        "Оправа фары",
        c,
        N,
        [
            (-0.021, 0.17),
            (0.011, 0.172),
            (0.031, 0.158),
            (0.045, 0.15),
            (0.050, 0.133),
            (0.044, 0.124),
            (0.031, 0.12),
            (-0.012, 0.12),
        ],
        chrome,
        36,
        True,
        colors={0: black, 1: black, 2: nickel, 4: iron, 5: black},
    )
    turn(
        "Стекло фары",
        c,
        N,
        [(0.033, 0.125), (0.048, 0.121), (0.057, 0.098), (0.065, 0.067), (0.067, 0.041)],
        lamp,
        32,
    )
    for v in range(-3, 4):
        t = 0.03 * v
        length = sqrt(0.116**2 - t * t)
        pts = [
            (x + t, 0.895 + u * length, -2.173 + 0.014 * ((u * length) ** 2 + t * t) / (0.116**2))
            for u in [-1, -0.66, -0.33, 0, 0.33, 0.66, 1]
        ]
        tube("Рифление рассеивателя", pts, 0.0019, lens, 5)
    box("Шторка лампы", (x, 0.872, -2.171), (0.117, 0.006, 0.003), white)
flat("Шильд  /  Рамка", (0, 0.893, -2.176), (0.128, 0.155), 0.023, 0.038, chrome)
flat("Шильд  /  Стекло", (0, 0.893, -2.182), (0.109, 0.137), 0.018, 0.016, badge)


def motif(x, y, z, factor, direction, bright=ice, shade=sky):
    def peak(verts, col, off):
        patch(
            "Горный силуэт",
            [(x + dx * factor * direction, y + dy * factor, z + off * direction) for dx, dy in verts],
            (0, 0, -direction * 0.002),
            col,
        )

    disk(
        "Полярное солнце",
        (x + 0.018 * direction * factor, y + 0.022 * factor, z + direction * 0.002),
        Z,
        0.017 * factor,
        0.005,
        ochre,
        17,
    )
    peak([(-0.047, -0.021), (-0.014, 0.033), (0.019, -0.017), (0.036, 0.004), (0.048, -0.021)], bright, 0.005)
    peak([(-0.035, -0.021), (-0.014, 0.011), (0.005, -0.021)], shade, 0.008)
    peak([(-0.04, -0.032), (0.041, -0.032), (0.03, -0.038), (-0.03, -0.038)], bright, 0.006)


motif(0, 0.891, -2.183, 1.0, -1, ice, badge)
for direction in (-1, 1):
    group(coll("Бампер " + ("передний" if direction < 0 else "задний"), endcaps))
    path = [
        (-0.964, 1.86),
        (-0.968, 2.01),
        (-0.933, 2.091),
        (-0.875, 2.123),
        (-0.742, 2.138),
        (0, 2.152),
        (0.742, 2.138),
        (0.875, 2.123),
        (0.933, 2.091),
        (0.968, 2.01),
        (0.964, 1.86),
    ]

    def fender(title, y, depth, rise, m, off=0, path=path, direction=direction):
        loops = []
        for i, (x, z) in enumerate(path):
            a = Vector(path[max(0, i - 1)])
            b = Vector(path[min(len(path) - 1, i + 1)])
            tang = (b - a).normalized()
            sec = []
            for w, h in [(-0.5, -0.4), (0.28, -0.5), (0.5, -0.29), (0.5, 0.32), (0.28, 0.5), (-0.5, 0.4)]:
                w = off + w * depth
                sec.append((x - tang.y * w, y + rise * h, direction * (z + tang.x * w)))
            loops.append(sec)
        strip(title, loops, m)

    fender("Бампер  /  Стальной профиль", 0.556, 0.138, 0.136, chrome)
    fender("Пояс бампера", 0.555, 0.034, 0.054, rubber, 0.072)
    for s in (-1, 1):
        box("Уголок бампера", (s * 0.975, 0.556, direction * 1.903), (0.15, 0.14, 0.123), black2, 0.023, 2)
        box("Кронштейн бампера", (s * 0.545, 0.521, direction * 2.045), (0.096, 0.073, 0.262), iron, 0.007)
        box("Клык  /  металл", (s * 0.547, 0.561, direction * 2.204), (0.092, 0.205, 0.117), chrome, 0.022, 2)
        box("Клык  /  резина", (s * 0.547, 0.565, direction * 2.239), (0.074, 0.21, 0.103), rubber, 0.021, 2)
    if direction == -1:
        flat("Воздухозаборник", (0, 0.415, -2.052), (1.429, 0.088), 0.037, 0.048, black2)
        for q in range(-8, 9):
            box("Перемычка", (q * 0.081, 0.415, -2.057), (0.018, 0.083, 0.01), iron)
        for s in [-1, 1]:
            x = s * 0.39
            rod("Опора доп. света", (x, 0.565, -2.17), (x, 0.711, -2.177), 0.03, iron)
            turn(
                "Корпус ПТФ",
                (x, 0.719, -2.157),
                N,
                [
                    (-0.021, 0.054),
                    (0.003, 0.084),
                    (0.049, 0.086),
                    (0.062, 0.075),
                    (0.062, 0.066),
                    (-0.014, 0.047),
                ],
                rubber,
                24,
                True,
                colors={2: alloy, 3: chrome},
            )
            turn(
                "Янтарное стекло",
                (x, 0.719, -2.157),
                N,
                [(0.051, 0.067), (0.065, 0.067), (0.072, 0.048)],
                ochre,
                24,
            )
            for k in [-1, 0, 1]:
                box("Защитная дуга", (x, 0.719 + 0.026 * k, -2.23), (0.123, 0.005, 0.006), iron)
group(coll("Задние фонари", endcaps))
for s in (-1, 1):
    x = s * 0.811
    box("Рамка фонаря", (x, 0.902, 2.077), (0.207, 0.409, 0.064), rubber, 0.029, 3)
    box("Обод", (x, 0.902, 2.107), (0.197, 0.398, 0.037), chrome, 0.017, 2)
    box("Подложка", (x, 0.902, 2.126), (0.18, 0.376, 0.029), black, 0.014, 2)
    for y, h, m in [(0.777, 0.093, white), (0.918, 0.17, red), (1.049, 0.077, orang)]:
        box("Секция фонаря", (x, y, 2.146), (0.163, h, 0.047), m, 0.014, 2)
        for j in range(1, round(h / 0.023)):
            box(
                "Рассеиватель",
                (x, y - h * 0.5 + j * h / round(h / 0.023), 2.171),
                (0.139, 0.004, 0.004),
                red2 if m == red else (gold if m == orang else nickel),
            )
    box("Рамка катафота", (s * 0.808, 0.407, 2.063), (0.189, 0.068, 0.025), black, 0.009)
    box("Катафот", (s * 0.808, 0.409, 2.077), (0.165, 0.049, 0.021), red, 0.008)
    rod("Кронштейн моста", (0.034, 0.359, 1.315), (s * 0.935, 0.391, 1.333), 0.063, iron, 0.008)
box("Редуктор", (0, 0.36, 1.33), (0.37, 0.253, 0.276), iron, 0.094, 2)
turn(
    "Глушитель",
    (0.581, 0.325, 2.026),
    Z,
    [
        (-0.57, 0.087),
        (-0.34, 0.101),
        (-0.14, 0.097),
        (-0.119, 0.043),
        (0.134, 0.045),
        (0.139, 0.037),
        (-0.055, 0.035),
    ],
    iron,
    18,
    colors={3: nickel, 4: alloy, 5: black},
)
disk("Выход трубы", (0.581, 0.325, 2.159), Z, 0.036, 0.003, black, 18)
# Drawn number plates: outlined characters are actual editable metal strokes.
alphabet = {
    "Р": [[(0, 0), (0, 1), (0.78, 1), (1, 0.82), (1, 0.61), (0.8, 0.47), (0, 0.47)]],
    "1": [[(0.08, 0.72), (0.59, 1), (0.59, 0)], [(0.05, 0), (1, 0)]],
    "0": [
        [(0.23, 0), (0, 0.14), (0, 0.86), (0.23, 1), (0.76, 1), (1, 0.86), (1, 0.14), (0.76, 0), (0.23, 0)]
    ],
    "7": [[(0.0, 1), (1, 1), (0.235, 0)]],
    "Д": [
        [(-0.11, -0.145), (-0.11, 0.1), (1.12, 0.1), (1.12, -0.145)],
        [(0.026, 0.117), (0.21, 0.39), (0.26, 1), (0.88, 1), (0.88, 0.1)],
    ],
    "2": [[(0, 0.8), (0.23, 1), (0.76, 1), (1, 0.82), (1, 0.59), (0, 0.0), (1, 0.0)]],
    "9": [
        [
            (0.98, 0.49),
            (0.23, 0.49),
            (0, 0.64),
            (0, 0.82),
            (0.23, 1),
            (0.76, 1),
            (1, 0.86),
            (1, 0.21),
            (0.75, 0),
            (0.27, 0),
        ]
    ],
    "С": [[(1, 0.83), (0.78, 1), (0.24, 1), (0, 0.8), (0, 0.24), (0.22, 0.0), (0.76, 0.0), (1, 0.2)]],
    "Е": [[(1, 1), (0, 1), (0, 0), (1, 0)], [(0, 0.49), (0.82, 0.49)]],
    "В": [
        [(0, 0), (0, 1), (0.73, 1), (0.98, 0.85), (0.98, 0.65), (0.75, 0.51), (0, 0.51)],
        [(0.75, 0.51), (1, 0.35), (1, 0.16), (0.73, 0), (0, 0)],
    ],
}


def letter(char, x, y, z, w, h, b, m, d):
    for linepts in alphabet[char]:
        tube(
            "Литера  /  " + char,
            [(x + d * w * (a - 0.5), y + h * (b1 - 0.5), z) for a, b1 in linepts],
            b * 0.5,
            m,
            6,
        )


def number(y, z, d):
    flat("Подномерник", (0, y, z), (0.595, 0.158), 0.018, -d * 0.022, black2)
    flat("Номерная пластина", (0, y, z + d * 0.009), (0.571, 0.134), 0.011, -d * 0.009, plate)
    for x in [-0.266, 0.266]:
        disk("Винт", (x, y, z + d * 0.012), Z, 0.0075, 0.009, iron, 10)
    for k, c in enumerate("Р107ДД"):
        letter(
            c,
            (-0.214 + 0.069 * k) * d,
            y + 0.002,
            z + d * 0.013,
            0.042,
            0.083 if c.isdigit() else 0.064,
            0.010,
            ink,
            d,
        )
    box("Код региона", (d * 0.174, y, z + d * 0.012), (0.004, 0.124, 0.004), ink)
    for k, c in enumerate("29"):
        letter(c, d * (0.201 + 0.034 * k), y + 0.013, z + d * 0.013, 0.024, 0.044, 0.006, ink, d)
    box("Нижняя черта", (d * 0.218, y - 0.026, z + d * 0.012), (0.059, 0.009, 0.006), badge)


group(coll("Номер и эмблемы", endcaps))
number(0.562, -2.258, -1)
group(bucket, gate)
number(0.912, 2.106, 1)
for k, c in enumerate("СЕВЕР"):
    letter(c, -0.577 + 0.056 * k, 0.929, 2.107, 0.032, 0.043, 0.005, chrome, 1)
flat("Номер серии", (0.511, 0.918, 2.106), (0.178, 0.069), 0.01, -0.015, badge)
for k, c in enumerate("107"):
    letter(c, 0.468 + 0.043 * k, 0.918, 2.112, 0.024, 0.038, 0.005, chrome, 1)

# Travelling kit. The right rear section stays free for the player's inventory.
group(coll("Экспедиционная корзина", travel))
for z in (-0.165, 1.05):
    box("Поперечина", (0, 1.931, z), (1.72, 0.051, 0.056), iron, 0.009, 2)
    for s in (-1, 1):
        rod("Высокая лапа", (s * 0.675, 1.931, z), (s * 0.844, 1.8, z), 0.052, nickel, 0.006, 0.094)
        box("Упор", (s * 0.819, 1.828, z), (0.132, 0.037, 0.113), rubber, 0.009)
        rod("Прижим", (s * 0.869, 1.84, z), (s * 0.891, 1.777, z), 0.021, iron, 0.004, 0.079)
        disk("Винт", (s * 0.862, 1.851, z), X, 0.017, 0.024, chrome, 8)
for i in range(-4, 5):
    box(
        "Рейка багажника",
        (i * 0.167, 1.972, 0.447),
        (0.072, 0.028, 1.578),
        nickel if i % 2 else alloy,
        0.008,
        2,
    )
    for z in (-0.272, 1.165):
        disk("Заклёпка", (i * 0.167, 1.987, z), Y, 0.009, 0.005, iron, 8)
for y in [1.961, 2.073]:
    tube(
        "Трубчатый борт",
        [(x, y, z) for x, z in rounded(0, 0.45, 1.555, 1.594, 0.092)],
        0.019 if y < 2 else 0.017,
        chrome,
        9,
        True,
    )
for s in [-1, 1]:
    for q in (-0.235, 0.219, 0.725, 1.135):
        rod("Стойка борта", (s * 0.777, 1.958, q), (s * 0.777, 2.069, q), 0.023, iron, 0.004, 0.033)
    for q in (-0.346, 1.246):
        rod("Стойка борта", (s * 0.527, 1.958, q), (s * 0.527, 2.069, q), 0.023, iron, 0.004)
group(coll("Чемодан  •  Дорожный", travel))
cx = -0.203
cz = 0.729
for y, h, m in [(1.993, 0.173, leather), (2.176, 0.108, caramel)]:
    pancake("Чемодан", (cx, y, cz), 0.917, 0.632, 0.058, h, m)
for y in (2.007, 2.153, 2.187, 2.277):
    tube(
        "Обтачка ранта",
        [(x, y, z) for x, z in rounded(cx, cz, 0.918, 0.632, 0.06)],
        0.0085,
        stitch if y != 2.187 else strap,
        7,
        True,
    )
for s in (-1, 1):
    for n in (-1, 1):
        x = cx + s * 0.401
        z = cz + n * 0.262
        box("Кожаный угол", (x, 2.262, z), (0.112, 0.06, 0.105), bolster, 0.022, 2)
        disk("Пистон", (x, 2.294, z), Y, 0.012, 0.008, gold, 9)
    x = cx + s * 0.304
    # A continuous loop wraps the case and the carrier beneath it.
    strip(
        "Стяжной ремень",
        [
            [
                (x + w, 2.119 + (y - 2.119) * (1 + dy / 0.1765), cz + (z - cz) * (1 + dy / 0.357))
                for w, dy in [(-0.024, -0.004), (0.024, -0.004), (0.024, 0.004), (-0.024, 0.004)]
            ]
            for z, y in rounded(cz, 2.119, 0.714, 0.353, 0.034)
        ],
        strap,
        closed=True,
    )
    for z in (cz - 0.357, cz + 0.357):
        box("Ремень", (x, 2.133, z), (0.049, 0.252, 0.012), strap, 0.004)
    box("Пряжка ремня", (x, 2.16, cz + 0.368), (0.073, 0.073, 0.018), gold, 0.007)
    box("Замок", (x, 2.159, cz + 0.381), (0.047, 0.046, 0.009), strap, 0.004)
    box("Язычок пряжки", (x + 0.006, 2.17, cz + 0.39), (0.009, 0.051, 0.009), gold)
    box("Латунная защёлка", (cx + s * 0.176, 2.159, 1.055), (0.062, 0.066, 0.024), gold, 0.009)
    box("Кнопка", (cx + s * 0.176, 2.184, 1.07), (0.037, 0.018, 0.012), chrome, 0.005)
    for z in [cz - 0.115, cz + 0.185]:
        disk("Кнопка ремня", (x, 2.299, z), Y, 0.009, 0.005, gold, 8)
    box("Серьга", (cx + s * 0.096, 2.115, 1.054), (0.047, 0.052, 0.025), gold, 0.007)
    rod("Крепление ручки", (cx + s * 0.096, 2.115, 1.054), (cx + s * 0.08, 2.102, 1.121), 0.022, strap, 0.006)
box("Ручка чемодана", (cx, 2.102, 1.12), (0.185, 0.031, 0.032), strap, 0.012, 2)
# Stamped luggage stickers
disk("Наклейка туриста", (cx - 0.061, 2.287, cz + 0.06), Y, 0.113, 0.005, ice, 24)
disk("Наклейка  /  Тайга", (cx - 0.061, 2.29, cz + 0.06), Y, 0.102, 0.005, badge, 24)
disk("Наклейка  /  Солнце", (cx - 0.01, 2.293, cz + 0.105), Y, 0.029, 0.004, ochre, 15)
for k in range(2):
    x = cx - 0.1 + k * 0.073
    z = cz + 0.055 - k * 0.012
    polyxz(
        "Наклейка  /  Ели",
        [(x - 0.042, z - 0.032), (x + 0.042, z - 0.032), (x, z + 0.067)],
        2.293 + k * 0.002,
        2.295 + k * 0.002,
        ice if not k else sky,
    )
flat("Марка", (cx - 0.209, 2.113, 1.047), (0.093, 0.069), 0.009, 0.006, ice)
flat("Билетик", (cx - 0.209, 2.113, 1.054), (0.068, 0.045), 0.006, 0.002, badge)
group(coll("Скатка  •  Плед", travel))
roll_center = (0.019, 2.154, -0.035)
turn(
    "Свёрнутый плед",
    roll_center,
    X,
    [(-0.604, 0.133), (-0.59, 0.157), (-0.526, 0.162), (0.55, 0.162), (0.599, 0.152), (0.607, 0.134)],
    blue,
    24,
)
for s in (-1, 1):
    for dx, w, c in [
        (0.498, 0.012, ice),
        (0.466, 0.024, canvas),
        (0.422, 0.014, ice),
        (0.325, 0.044, strap),
        (0.575, 0.013, canvas),
    ]:
        turn(
            "Ткань и завязки",
            roll_center,
            X,
            [
                (s * (dx - w * 0.5), 0.157),
                (s * (dx - w * 0.5), 0.165),
                (s * (dx + w * 0.5), 0.165),
                (s * (dx + w * 0.5), 0.157),
            ],
            c,
            24,
            True,
        )
    box("Пряжка скатки", (0.019 + s * 0.325, 2.165, -0.199), (0.068, 0.064, 0.019), gold, 0.008)
    box("Ремешок скатки", (0.019 + s * 0.325, 2.165, -0.212), (0.041, 0.045, 0.009), bolster)
    tube(
        "Торец скатки",
        [
            (
                0.019 + s * 0.608,
                2.154 + (0.022 + i * 0.00145) * sin(i * 0.247),
                -0.035 + (0.022 + i * 0.00145) * cos(i * 0.247),
            )
            for i in range(71)
        ],
        0.0055,
        canvas,
        5,
    )
    box("Хомут", (0.019 + s * 0.325, 1.977, -0.016), (0.045, 0.079, 0.049), strap, 0.007)
# Touring club medallion on rear glass
group(coll("Клубная наклейка", doors), gate)
at = Vector((0.503, 1.326, tail(1.326)))
normal = Vector((0, 0.31, 1)).normalized()
disk("Озёрный маршрут", at + normal * 0.003, normal, 0.087, 0.007, ice, 26)
disk("Небо", at + normal * 0.008, normal, 0.079, 0.006, badge, 26)
disk("Луна", at + Vector((0.027, 0.023, -0.023 * 0.31)) + normal * 0.013, normal, 0.025, 0.005, ochre, 16)


def decal(poly, m, offset):
    patch("Наклейка", [(at.x + x, at.y + y, at.z - y * 0.31 + offset) for x, y in poly], (0, 0, 0.002), m)


decal([(-0.071, -0.014), (-0.019, 0.053), (0.03, -0.013), (0.058, 0.015), (0.071, -0.014)], ice, 0.017)
decal([(-0.055, -0.014), (-0.015, 0.026), (0.018, -0.014)], blue, 0.021)
decal([(-0.065, -0.022), (0.065, -0.022), (0.045, -0.039), (-0.041, -0.039)], sky, 0.019)
decal([(-0.04, -0.045), (0.04, -0.045), (0.026, -0.058), (-0.024, -0.058)], ochre, 0.019)

# Cabin. Coordinates match seat/IK targets. Godot supplies the controls, hands and media.
for s in (-1, 1):
    x = s * 0.44
    group(coll(("Водительское" if s < 0 else "Пассажирское") + "  •  кресло", interior))
    box("Каркас сиденья", (x, 0.65, 0.116), (0.515, 0.211, 0.5), inter, 0.039, 2)
    for k in (-1, 1):
        box("Салазки", (x + k * 0.216, 0.566, 0.074), (0.048, 0.047, 0.641), alloy, 0.007)
    box("Подушка", (x, 0.823, 0.109), (0.672, 0.227, 0.645), seat, 0.061, 3)
    box("Центральная часть", (x, 0.913, 0.093), (0.415, 0.065, 0.551), fabric, 0.029, 2)
    for k in (-1, 1):
        box("Валик подушки", (x + k * 0.263, 0.92, 0.116), (0.121, 0.112, 0.565), seat, 0.044, 2)
        box("Кант сиденья", (x + k * 0.204, 0.944, 0.089), (0.009, 0.013, 0.508), piping, 0.003)
    box("Спинка", (x, 1.139, 0.405), (0.661, 0.578, 0.149), bolster, 0.061, 3, (0.12, 0, 0))
    box("Вкладка спинки", (x, 1.163, 0.321), (0.433, 0.465, 0.064), fabric, 0.027, 2, (0.12, 0, 0))
    for k in (-1, 1):
        box("Боковина", (x + k * 0.264, 1.163, 0.319), (0.128, 0.526, 0.147), seat, 0.053, 3, (0.12, 0, 0))
        box(
            "Кант спинки",
            (x + k * 0.204, 1.168, 0.277),
            (0.012, 0.455, 0.012),
            piping,
            0.005,
            1,
            (0.12, 0, 0),
        )
        pipe(
            "Подголовник  /  сталь",
            (x + k * 0.091, 1.391, 0.441),
            (x + k * 0.091, 1.53, 0.441),
            0.012,
            chrome,
        )
    for k in range(-2, 3):
        box("Шов", (x + 0.072 * k, 1.164, 0.286), (0.006, 0.418, 0.01), stitch, 0.002, 1, (0.12, 0, 0))
        box("Шов", (x + 0.072 * k, 0.946, 0.083), (0.005, 0.007, 0.47), stitch)
    box("Подголовник", (x, 1.517, 0.454), (0.362, 0.181, 0.159), seat, 0.053, 3, (0.16, 0, 0))
    box("Рант подголовника", (x, 1.524, 0.438), (0.369, 0.174, 0.017), bolster, 0.008, 2, (0.16, 0, 0))
    box("Карман", (x, 1.062, 0.479), (0.487, 0.216, 0.054), seat, 0.023, 2, (0.12, 0, 0))
    box("Кромка кармана", (x, 1.161, 0.517), (0.466, 0.026, 0.008), stitch, 0.003)
    box("Пряжка ремня", (s * 0.11, 0.921, 0.264), (0.044, 0.109, 0.068), black, 0.009)
    box("Защёлка ремня", (s * 0.11, 0.978, 0.264), (0.037, 0.013, 0.051), red2, 0.004)
    box("Напольный коврик", (x, 0.562, -0.521), (0.531, 0.02, 0.537), rubber, 0.008)
    for k in range(-3, 4):
        box("Ребро коврика", (x + k * 0.062, 0.574, -0.521), (0.015, 0.006, 0.492), black2)
group(coll("Задний диван", interior))
box("Основание дивана", (0, 0.739, 1.076), (1.541, 0.236, 0.49), inter, 0.033, 2)
box("Задний диван", (0, 0.854, 1.03), (1.508, 0.19, 0.557), seat, 0.06, 3)
box("Спинка дивана", (0, 1.131, 1.349), (1.52, 0.493, 0.144), seat, 0.053, 2, (0.112, 0, 0))
for s in [-1, 1]:
    box("Вставка дивана", (s * 0.399, 0.931, 1.015), (0.598, 0.07, 0.45), fabric, 0.033, 2)
    box("Обивка", (s * 0.399, 1.151, 1.261), (0.582, 0.378, 0.062), fabric, 0.025, 2, (0.11, 0, 0))
    for j in range(-3, 4):
        box(
            "Шов дивана",
            (s * 0.399 + j * 0.076, 1.159, 1.23),
            (0.008, 0.309, 0.008),
            stitch,
            rot=(0.11, 0, 0),
        )
    box("Подголовник задний", (s * 0.435, 1.416, 1.371), (0.334, 0.14, 0.167), seat, 0.049, 3, (0.132, 0, 0))
group(coll("Внутренняя отделка", interior))
box("Нижняя кромка панели", (0, 0.97, -0.779), (1.681, 0.081, 0.271), inter, 0.026, 2)
box("Полка со стороны пассажира", (0.473, 0.925, -0.73), (0.672, 0.035, 0.194), bolster, 0.011)
box("Кант полки", (0.473, 0.944, -0.637), (0.677, 0.014, 0.024), nickel, 0.006)
box("Кромка торпедо", (0, 1.068, -0.611), (1.678, 0.019, 0.018), nickel, 0.005)
box("Тоннель", (0, 0.681, 0.091), (0.226, 0.282, 1.193), matting, 0.053, 2)
box("Тоннель  /  рамка", (0, 0.902, -0.332), (0.216, 0.026, 0.245), alloy, 0.009)
turn(
    "Чехол рычага",
    (0, 0.928, -0.327),
    Y,
    [
        (-0.013, 0.09),
        (0.005, 0.087),
        (0.01, 0.063),
        (0.021, 0.071),
        (0.026, 0.05),
        (0.039, 0.061),
        (0.047, 0.036),
    ],
    rubber,
    14,
)
for i in [-1, 1]:
    box("Воздуховод боковой", (i * 0.807, 1.218, -0.865), (0.086, 0.015, 0.201), black, 0.006)
    for j in range(6):
        box("Жалюзи", (i * 0.807, 1.227, -0.931 + 0.026 * j), (0.071, 0.005, 0.009), iron)
box("Коврик для вещей", (0.491, 1.219, -0.832), (0.452, 0.012, 0.22), black, 0.003)
for y in [1.01, 1.049]:
    box("Климат  /  прорезь", (0, y, -0.624), (0.248, 0.018, 0.032), black, 0.005)
    for i in [-1, 1]:
        box("Метка", (i * 0.099, y, -0.606), (0.023, 0.007, 0.008), red2 if i > 0 else badge)
    box(
        "Климат  /  ползунок",
        ((0.063 if y > 1.02 else -0.044), y, -0.592),
        (0.026, 0.017, 0.041),
        chrome,
        0.005,
    )
# Model in the local plane of the instruments, then tilt the whole assembly.
# +Z faces the driver. Dial scales and pointers share a centre and local Z.
dash = coll("Торпедо", interior)
group(dash)
box("Приборная панель", (0, 1.09, -0.83), (1.72, 0.245, 0.39), inter, 0.024, 2)
box("Вставка  /  шпон", (0, 1.14, -0.625), (1.67, 0.15, 0.021), wood, 0.008)
box("Кант шпона", (0, 1.069, -0.613), (1.65, 0.004, 0.003), nickel)
instruments = coll("Щиток  •  820 мм", dash)
cluster = anchor("Cluster", parent=base, col=instruments)
group(instruments, cluster)
strip(
    "Щиток  /  кожух",
    [
        [(a, b, z) for a, b in rounded(0, y, w, h, r, 5)]
        for y, z, w, h, r in [
            (-0.011, -0.102, 0.775, 0.135, 0.035),
            (0, -0.045, 0.814, 0.175, 0.028),
            (0, -0.004, 0.814, 0.175, 0.028),
            (0, 0.001, 0.802, 0.165, 0.025),
        ]
    ],
    inter,
    colors={2: black2},
)
flat("Щиток  /  тонкая окантовка", (0, 0, 0.001), (0.801, 0.164), 0.024, 0.001, nickel, 5)
flat("Щиток  /  лицевая панель", (0, 0, 0.002), (0.796, 0.159), 0.022, 0.001, black, 5)
# Continuous curved sun hood, with a narrow rolled edge at the front.
strip(
    "Козырёк  /  завальцовка",
    [
        [(a, b, z) for a, b in rounded(0, y, w, h, 0.005, 3)]
        for y, z, w, h in [
            (0.055, -0.102, 0.776, 0.012),
            (0.082, -0.045, 0.819, 0.015),
            (0.084, 0.016, 0.820, 0.012),
            (0.083, 0.022, 0.814, 0.010),
        ]
    ],
    inter,
    colors={2: black2},
)
box("Щиток  /  латунь", (0, -0.082, 0.003), (0.757, 0.003, 0.004), gold)

face_ink = rgb("Шкалы  /  эмаль", "172728", slot="Dial")
rim_ink = rgb("Шкалы  /  рант", "b3a582", slot="Dial")
ring_ink = rgb("Шкалы  /  тень", "091718", slot="Dial")
graduation = rgb("Шкалы  /  фосфор", "ffeac0", slot="Dial")
minor = rgb("Шкалы  /  деления", "a5c1b2", slot="Dial")
danger = rgb("Шкалы  /  предел", "ff6950", slot="Dial")
pointer_ink = rgb("Стрелки  /  янтарь", "ffb056", slot="Dial")
hub_ink = rgb("Стрелки  /  колпачки", "cba779", slot="Dial")
signals = anchor("Signals", (-0.095, 0, 0.003), cluster, instruments, axis=True)
group(instruments, signals)
flat("Табло  /  корпус", (-0.095, 0, 0.003), (0.084, 0.155), 0.009, 0.003, black2)
flat("Табло  /  передача", (-0.095, 0.057, 0.006), (0.052, 0.035), 0.005, 0.002, ring_ink)
for i in range(3):
    flat("Табло  /  окошко", (-0.095, 0.029 - i * 0.020, 0.006), (0.069, 0.018), 0.004, 0.002, ring_ink)
for y in [-0.052, -0.057]:
    box("Табло  /  насечка", (-0.095, y, 0.007), (0.043, 0.0014, 0.002), gold)


def scale_text(dial, col, value, x, y, size=0.014, color=graduation):
    # Keep the Bfont numerals editable. The exporter bakes them into the dial.
    font = bpy.data.curves.new("Шкала  /  " + value, type="FONT")
    font.body = value
    font.size = size
    font.resolution_u = 3
    font.align_x = "CENTER"
    font.align_y = "CENTER"
    font.materials.append(color)
    number = bpy.data.objects.new(font.name, font)
    col.objects.link(number)
    number.parent = dial
    number.location = P((x, y, 0.0072))
    number.rotation_euler.x = pi / 2


def scale_symbol(key, x):
    # Enamel pictograms. Coordinates on the dial are in millimetres.
    def stamp(shape, color=minor, z=0.0065):
        patch(
            "Знак  /  " + key,
            [(x + u * 0.001, 0.019 + v * 0.001, z) for u, v in shape],
            (0, 0, 0.0003),
            color,
        )

    if key == "Fuel":
        stamp(
            [
                (-8, -7),
                (4, -7),
                (4, -5),
                (2, -5),
                (2, 1),
                (4, 1),
                (4, -4),
                (5, -5),
                (8, -5),
                (9, -4),
                (9, 4),
                (5, 8),
                (4, 7),
                (7, 3),
                (7, -3),
                (6, -3),
                (6, 2),
                (5, 3),
                (2, 3),
                (2, 7),
                (1, 8),
                (-5, 8),
                (-6, 7),
                (-6, -5),
                (-8, -5),
            ]
        )
        stamp([(-4, 1), (0, 1), (0, 6), (-4, 6)], face_ink, 0.007)
    elif key == "Oil":
        stamp(
            [
                (-10, 3),
                (-7, 1),
                (-7, -5),
                (2, -5),
                (8, 2),
                (5, 2),
                (1, 0),
                (-2, 3),
                (-2, 5),
                (0, 5),
                (0, 7),
                (-6, 7),
                (-6, 5),
                (-4, 5),
                (-4, 3),
            ]
        )
        stamp([(8, 1), (6, -3), (7, -5), (9, -5), (10, -3)])
    elif key == "Temperature":
        stamp(
            [
                (-4, 8),
                (-1, 8),
                (-1, 6),
                (4, 6),
                (4, 4),
                (-1, 4),
                (-1, 2),
                (3, 2),
                (3, 0),
                (-1, 0),
                (-1, -1),
                (1, -3),
                (-6, -3),
                (-4, -1),
            ]
        )
        stamp(
            [
                (-9, -5),
                (-6, -4),
                (-2, -5),
                (2, -4),
                (6, -5),
                (9, -4),
                (9, -6),
                (6, -7),
                (2, -6),
                (-2, -7),
                (-6, -6),
                (-9, -7),
            ]
        )
    elif key == "Pressure":
        stamp(
            [
                (-8, -2),
                (-10, 0),
                (-10, 3),
                (-8, 5),
                (-5, 5),
                (-3, 8),
                (1, 8),
                (4, 5),
                (4, 4),
                (7, 4),
                (9, 2),
                (9, 0),
                (7, -2),
            ]
        )
        for y in (-4, -7):
            stamp([(-6, y), (7, y), (5, y - 1.6), (-8, y - 1.6)])
    elif key == "Speed":
        stamp([(-12, -3), (-4, 7), (0, 2), (3, 4), (11, -3), (3, 0), (0, -3), (-4, 2), (-9, -3)])
        stamp([(-10, -5), (10, -5), (8, -7), (-8, -7)])
        disk("Полярное солнце", (x + 0.006, 0.025, 0.0068), Z, 0.0028, 0.0005, rim_ink, 12)


def instrument(key, title, x, r, rest):
    col = coll(title, instruments)
    dial = anchor("Gauge" + key, (x, 0, 0), cluster, col, axis=True)
    group(col, dial)
    large = key in ("Speed", "Rpm")
    arc = 2.18 if large else 1.68
    n = 48 if large else 32
    # The sloping rim and the recessed face are a single turned part.
    turn(
        "Обод  /  " + title,
        (x, 0, 0),
        Z,
        [(0.003, r), (0.008, r), (0.010, r * 0.98), (0.010, r * 0.955), (0.006, r * 0.89)],
        face_ink,
        n,
        colors={0: ring_ink, 1: rim_ink, 2: rim_ink, 3: ring_ink},
    )
    divisions = 24 if large else 6
    for i in range(divisions + 1):
        angle = arc * (1 - 2 * i / divisions)
        major = i % (6 if large else 3) == 0
        length = 0.149 if major else (0.095 if not large or i % 2 == 0 else 0.058)
        width = 0.043 if major else (0.023 if large else 0.031)
        rad = (0.865 - length * 0.5) * r
        warning = i == 0 if key in ("Fuel", "Oil") else i >= divisions - (2 if large else 0)
        color = danger if warning else (graduation if major else minor)
        box(
            "Риски  /  " + title,
            (x - sin(angle) * rad, cos(angle) * rad, 0.0066),
            (width * r, length * r, 0.0007),
            color,
            rot=(0, 0, angle),
        )
    if large:
        marks = ("0", "30", "60", "90", "120") if key == "Speed" else ("0", "1,5", "3", "4,5", "6")
        for i, value in enumerate(marks):
            angle = arc * (1 - 2 * i / (len(marks) - 1))
            distance = r * 0.53
            dx = -sin(angle) * distance * (1.155 if i in (0, len(marks) - 1) else 1)
            scale_text(dial, col, value, dx, cos(angle) * distance)
    if key == "Rpm":
        scale_text(dial, col, "x1000", 0, 0.019, 0.0105, minor)
    else:
        scale_symbol(key, x)
    axis_z = 0.010
    pivot = anchor("Needle" + key, (x, 0, axis_z), dial, col, axis=True)
    group(col, pivot)
    w = 0.0026 if large else 0.0021
    patch(
        "Стрелка  /  " + title,
        [
            (x + dx, y * r, axis_z)
            for dx, y in [(-w, -0.105), (w, -0.105), (w * 0.66, 0.74), (0, 0.816), (-w * 0.66, 0.74)]
        ],
        (0, 0, 0.0018),
        pointer_ink,
    )
    hub = 0.0054 if large else 0.0038
    disk("Колпачок  /  " + title, (x, 0, 0.012), Z, hub, 0.004, hub_ink, 16, 0.0008)
    disk("Винт  /  " + title, (x, 0, 0.0142), Z, hub * 0.47, 0.0006, ring_ink, 12)
    # Pose for the studio. The exported pointer is neutral at twelve o'clock.
    pivot.rotation_euler.y = -arc * (1 - 2 * rest)


instrument("Speed", "Спидометр", -0.221, 0.074, 0)
instrument("Rpm", "Тахометр", 0.031, 0.074, 0)
instrument("Fuel", "Бензин", -0.345, 0.045, 0.78)
instrument("Oil", "Масло", 0.154, 0.045, 0.88)
instrument("Temperature", "Температура", 0.249, 0.045, 0.55)
instrument("Pressure", "Барометр", 0.345, 0.045, 0.58)
cluster.rotation_euler.x = -0.514
cluster.location = P((-0.345, 1.281, -0.739))
bpy.context.view_layer.update()
# The remaining controls in this collection are previews of game components.
group(extras)
box("Колонка", (-0.44, 1.13, -0.554), (0.066, 0.075, 0.17), black, 0.008)
# Steering axis coincides with the existing driver's hands in the game.
wheel_center = Vector((-0.44, 1.15, -0.465))
steering = anchor("Steering", wheel_center, base)
group(coll("Рулевое колесо", interior), steering)
tilt = Matrix.Rotation(-0.31, 3, "X")
normal = tilt @ Vector(Z)


def wp(x, y, z):
    return wheel_center + tilt @ Vector((x, y, z))


turn(
    "Бакелитовый обод",
    wheel_center,
    normal,
    [(sin(tau * i / 8) * 0.010, 0.151 + cos(tau * i / 8) * 0.010) for i in range(8)],
    black2,
    44,
    True,
)
for sign in [-1, 1]:
    cheek = [
        (0.024, 0.012),
        (0.065, 0.004),
        (0.136, -0.005),
        (0.151, -0.002),
        (0.149, -0.033),
        (0.064, -0.027),
        (0.024, -0.027),
    ]
    patch("Накладка спицы", [wp(sign * x, y, 0.002) for x, y in cheek], normal * -0.012, alloy, 0.002)
    patch(
        "Ребро спицы",
        [wp(sign * x, y, 0.003) for x, y in [(0.037, 0.009), (0.14, -0.005), (0.14, -0.008), (0.037, 0.005)]],
        normal * 0.001,
        chrome,
    )
    for k in range(3):
        x = 0.067 + k * 0.026
        y = -0.012 - 0.0026 * k
        radius = 0.010 - k * 0.0017
        disk("Отверстие  /  фаска", wp(sign * x, y, 0.003), normal, radius, 0.003, nickel, 12)
        disk("Отверстие  /  углубление", wp(sign * x, y, 0.004), normal, radius - 0.0015, 0.002, rubber, 12)
    box(
        "Обхват спицы",
        wp(sign * 0.143, -0.019, 0),
        (0.021, 0.041, 0.023),
        inter,
        0.006,
        2,
        axes=tilt @ Matrix.Rotation(-0.121 * sign, 3, "Z"),
    )
turn(
    "Ступица",
    wheel_center,
    normal,
    [(-0.051, 0.026), (-0.016, 0.046), (-0.012, 0.05), (0.009, 0.049), (0.014, 0.045), (0.014, 0.04)],
    black2,
    28,
    colors={3: nickel, 4: chrome},
)
disk("Кнопка сигнала", wp(0, 0, 0.017), normal, 0.039, 0.012, wood, 30, 0.004)
disk("Обод эмблемы", wp(0, 0, 0.023), normal, 0.026, 0.004, gold, 28, 0.001)
disk("Эмаль", wp(0, 0, 0.025), normal, 0.023, 0.002, badge, 28)
disk("Полярное солнце", wp(0.008, 0.009, 0.026), normal, 0.005, 0.002, ochre, 14)
for name, points in [
    (
        "Хребет",
        [
            (-0.018, -0.003),
            (-0.006, 0.011),
            (0.000, 0.003),
            (0.004, 0.006),
            (0.016, -0.003),
            (0.005, 0.001),
            (0, -0.004),
            (-0.006, 0.004),
            (-0.013, -0.003),
        ],
    ),
    ("Полоса", [(-0.015, -0.007), (0.015, -0.007), (0.011, -0.01), (-0.011, -0.01)]),
]:
    patch(name, [wp(x, y, 0.026) for x, y in points], normal * 0.001, cream)
group(extras)
pipe("Рычаг КПП", (0, 0.94, -0.314), (0, 1.089, -0.34), 0.013, chrome)
box("Рукоятка КПП", (0, 1.095, -0.34), (0.068, 0.063, 0.071), wood, 0.027, 3)
# DIN-style head unit. Build on a flat local datum, then angle the complete
# unit towards the occupants. All controls move in this same coordinate space.
deck = coll("Магнитола  •  Север 107", dash)
stereo = anchor("Stereo", parent=base, col=deck, axis=True)
group(deck, stereo)
flat("Радио  /  оправа", (0, 0, -0.015), (0.277, 0.101), 0.011, 0.026, rubber, 5)
flat("Радио  /  рамка", (0, 0, 0.011), (0.272, 0.096), 0.009, 0.003, nickel, 5)
flat("Радио  /  бакелит", (0, 0, 0.014), (0.265, 0.090), 0.006, 0.002, black2, 4)
flat("Радио  /  ниша", (0, 0, 0.016), (0.162, 0.082), 0.005, 0.002, rubber)
flat("Радио  /  прорезь", (0, -0.022, 0.018), (0.154, 0.029), 0.003, 0.001, ink)
flat("Радио  /  кассетоприёмник", (0, -0.022, 0.019), (0.150, 0.026), 0.002, 0.001, ring_ink)
# The dial glass and the position of the live readout belong to the same pivot.
display = anchor("Display", (0.020, 0.018, 0.022), stereo, deck, axis=True)
group(deck, display)
flat("Радио  /  латунь", (0.020, 0.018, 0.018), (0.111, 0.037), 0.004, 0.001, rim_ink)
flat("Радио  /  окошко", (0.020, 0.018, 0.019), (0.108, 0.034), 0.003, 0.001, ring_ink)
flat("Радио  /  стекло", (0.020, 0.018, 0.020), (0.104, 0.031), 0.002, 0.001, face_ink)
group(deck, stereo)
for x in [-0.107, 0.107]:
    disk("Радио  /  шайба", (x, 0, 0.018), Z, 0.024, 0.004, nickel, 32, 0.001)
    disk("Радио  /  гнездо", (x, 0, 0.020), Z, 0.022, 0.003, rubber, 32)
    for y in [-0.034, -0.030, 0.030, 0.034]:
        flat("Радио  /  рифление", (x, y, 0.016), (0.031, 0.0018), 0.0008, 0.001, iron, 2)


def skip_symbol(x, y, z, direction):
    # Printed transport symbols stay attached to the moving control.
    for offset in [-0.009, -0.001]:
        patch(
            "Переключение",
            [(x + (offset + u) * direction, y + v, z) for u, v in [(0, -0.0065), (0.007, 0), (0, 0.0065)]],
            (0, 0, 0.0007),
            graduation,
        )
    box(
        "Переключение  /  ограничитель",
        (x + 0.008 * direction, y, z + 0.00035),
        (0.002, 0.013, 0.0007),
        graduation,
    )


for x, name in [(-0.107, "Power"), (0.107, "Tuner")]:
    knob = anchor(name, (x, 0, 0.031), stereo, deck, axis=True)
    group(deck, knob)
    turn(
        "Ручка  /  насечка",
        (x, 0, 0),
        Z,
        [(0.017, 0.017), (0.021, 0.020), (0.035, 0.020), (0.038, 0.0185), (0.038, 0.016), (0.037, 0.0155)],
        rubber,
        32,
        colors={2: nickel, 3: nickel},
    )
    for i in range(16):
        a = tau * i / 16
        box(
            "Ручка  /  грань",
            (x - sin(a) * 0.020, cos(a) * 0.020, 0.028),
            (0.0018, 0.001, 0.012),
            black2,
            rot=(0, 0, a),
        )
    if name == "Power":
        tube(
            "Питание",
            [
                (x + 0.009 * sin(a), 0.009 * cos(a), 0.0378)
                for a in [0.55 + (tau - 1.1) * i / 22 for i in range(23)]
            ],
            0.00145,
            pointer_ink,
            6,
        )
        box("Питание  /  риска", (x, 0.006, 0.0378), (0.0029, 0.012, 0.002), pointer_ink)
    else:
        skip_symbol(x, 0, 0.0372, 1)
        box("Тюнер  /  метка", (x, 0.017, 0.0385), (0.003, 0.003, 0.001), pointer_ink)

previous = anchor("Previous", (-0.056, 0.018, 0.024), stereo, deck, axis=True)
group(deck, previous)
flat("Кнопка  /  обод", (-0.056, 0.018, 0.018), (0.035, 0.034), 0.005, 0.006, nickel)
flat("Кнопка  /  назад", (-0.056, 0.018, 0.024), (0.031, 0.030), 0.003, 0.002, black2)
skip_symbol(-0.056, 0.018, 0.0262, -1)

carrier = coll("Лоток и носители", deck)
tray = anchor("MediaTray", (0, -0.022, 0.023), stereo, carrier, axis=True)
group(carrier, tray)
box("Лоток  /  дно", (0, -0.027, -0.043), (0.143, 0.005, 0.126), black2)
for side in [-1, 1]:
    box("Лоток  /  борт", (side * 0.070, -0.022, -0.043), (0.003, 0.006, 0.126), rubber)
    box("Лоток  /  салазки", (side * 0.066, -0.023, -0.043), (0.003, 0.003, 0.121), nickel)
flat("Лоток  /  фланец", (0, -0.022, 0.020), (0.146, 0.022), 0.003, 0.004, nickel)
flat("Лоток  /  крышка", (0, -0.022, 0.024), (0.142, 0.019), 0.002, 0.002, black2)
patch(
    "Выброс",
    [(-0.009, -0.024, 0.026), (0.009, -0.024, 0.026), (0, -0.015, 0.026)],
    (0, 0, 0.001),
    pointer_ink,
)
box("Выброс  /  черта", (0, -0.027, 0.0265), (0.018, 0.002, 0.001), pointer_ink)
for side in [-1, 1]:
    box("Лоток  /  кант", (side * 0.041, -0.022, 0.0265), (0.044, 0.0015, 0.001), rim_ink)

# Only the selected medium is shown in Godot. Both nest behind the closed fascia.
disc = anchor("CompactDisc", (0, -0.023, -0.042), tray, carrier, axis=True)
group(carrier, disc)
turn(
    "Диск  /  дорожки",
    (0, -0.023, -0.042),
    (0, 1, 0),
    [
        (-0.001, 0.0075),
        (-0.001, 0.060),
        (0.001, 0.060),
        (0.001, 0.055),
        (0.001, 0.051),
        (0.001, 0.021),
        (0.001, 0.014),
        (0.001, 0.011),
        (0.001, 0.0075),
    ],
    nickel,
    40,
    closed=True,
    colors={2: chrome, 3: blue, 4: cream, 5: leather, 6: chrome, 7: rubber},
)
for i in range(3):
    box("Диск  /  этикетка", (0, -0.0217, -0.079 + i * 0.003), (0.037 - i * 0.007, 0.0004, 0.0015), ink)
box("Диск  /  метка", (0, -0.0217, -0.007), (0.025, 0.0004, 0.005), leather)

tape = anchor("Cassette", (0, -0.016, -0.041), tray, carrier, axis=True)
group(carrier, tape)
pancake("Кассета  /  кожух", (0, -0.022, -0.041), 0.102, 0.064, 0.004, 0.011, rubber)
pancake("Кассета  /  наклейка", (0, -0.011, -0.044), 0.094, 0.045, 0.004, 0.0005, cream)
for z, width, m in [(-0.062, 0.004, leather), (-0.057, 0.002, gold), (-0.026, 0.003, blue)]:
    box("Кассета  /  полоса", (0, -0.0101, z), (0.089, 0.0006, width), m)
pancake("Кассета  /  окно", (0, -0.0105, -0.043), 0.069, 0.021, 0.009, 0.0007, black)
box("Кассета  /  плёнка", (0, -0.0095, -0.043), (0.019, 0.0007, 0.009), wood)
for x in [-0.021, 0.021]:
    disk("Кассета  /  катушка", (x, -0.0093, -0.043), (0, 1, 0), 0.0075, 0.0013, cream, 16)
    disk("Кассета  /  ось", (x, -0.0085, -0.043), (0, 1, 0), 0.004, 0.001, rubber, 8)
for x in [-0.045, 0.045]:
    for z in [-0.069, -0.014]:
        disk("Кассета  /  винт", (x, -0.0105, z), (0, 1, 0), 0.0014, 0.0014, nickel, 8)

stereo.rotation_euler.x = -0.12
stereo.location = P((0.04, 1.125, -0.607))
bpy.context.view_layer.update()
group(extras)
for i in range(2):
    x = -0.79 + 0.78 * i
    rod("Дворник", (x, 1.158, -1.17), (x + 0.42, 1.188, -1.163), 0.012, iron)
    rod("Щётка", (x + 0.22, 1.182, -1.153), (x + 0.69, 1.182, -1.153), 0.016, black)
box("Зеркало заднего вида", (0, 1.658, -0.799), (0.268, 0.076, 0.035), black, 0.013, 2)
box("Крепление зеркала", (0, 1.72, -0.799), (0.035, 0.107, 0.032), iron, 0.009)

# Engine compartment. The bright filler is the service hand target.
group(coll("Блок и радиатор", metal))
box("Лоток под двигатель", (0, 0.618, -1.519), (1.485, 0.232, 0.946), black2, 0.043, 2)
box("Радиатор", (0, 0.799, -1.945), (1.211, 0.288, 0.101), iron, 0.021)
box("Поперечина радиатора", (0, 0.965, -1.961), (1.442, 0.052, 0.086), paint, 0.011)
for s in (-1, 1):
    box("Внутреннее крыло", (s * 0.762, 0.977, -1.572), (0.158, 0.087, 0.882), paint, 0.02, 2)
    disk("Стакан стойки", (s * 0.732, 1.023, -1.434), Y, 0.088, 0.043, black, 20)
    disk("Тарелка стойки", (s * 0.732, 1.049, -1.434), Y, 0.063, 0.017, alloy, 16)
    disk("Опорная гайка", (s * 0.732, 1.061, -1.434), Y, 0.023, 0.02, iron, 6)
    for i in range(3):
        disk("Крепёж радиатора", (s * (0.214 + i * 0.197), 0.995, -1.961), Y, 0.012, 0.014, nickel, 6)
box("Блок цилиндров", (-0.109, 0.777, -1.586), (0.444, 0.35, 0.605), iron, 0.037, 2)
box("Прокладка крышки", (-0.109, 0.947, -1.593), (0.389, 0.061, 0.612), rubber, 0.019)
box("Клапанная крышка", (-0.109, 0.988, -1.593), (0.369, 0.086, 0.596), nickel, 0.025, 2)
for i in [-2, -1, 0, 1, 2]:
    box("Продольное ребро", (-0.114 + 0.046 * i, 1.034, -1.606), (0.015, 0.014, 0.438), alloy, 0.003)
for z in [-1.34, -1.846]:
    for s in (-1, 1):
        disk("Гайка головки", (-0.111 + s * 0.144, 1.033, z), Y, 0.014, 0.017, iron, 6)
disk("Маслозаливная горловина", (-0.14, 1.010, -1.921), Y, 0.056, 0.088, iron, 18)
oil = anchor("Oil", (-0.14, 1.054, -1.921), base, axis=True)
group(bucket, oil)
disk("Крышка маслозаливной горловины", (-0.14, 1.054, -1.921), Y, 0.046, 0.026, ochre, 14, 0.004)
box("Ребро пробки", (-0.14, 1.073, -1.921), (0.073, 0.017, 0.018), gold, 0.004)
group(coll("Навесное оборудование", metal))
pipe("Патрубок", (0, 0.86, -1.546), (0.436, 0.86, -1.545), 0.068, iron, 12)
turn(
    "Воздушный фильтр",
    (0.306, 0.955, -1.512),
    Y,
    [
        (-0.095, 0.182),
        (-0.081, 0.202),
        (-0.063, 0.192),
        (0.027, 0.192),
        (0.035, 0.202),
        (0.054, 0.189),
        (0.067, 0.104),
        (0.069, 0.034),
    ],
    black,
    24,
    colors={1: alloy, 3: alloy, 4: iron, 5: black2},
)
disk("Барашек", (0.306, 1.029, -1.512), Y, 0.026, 0.023, chrome, 6)
box("Воздухозаборник", (0.39, 0.922, -1.732), (0.135, 0.095, 0.324), black, 0.013, 1, (0, -0.254, 0))
for i in range(4):
    z = -1.396 - 0.125 * i
    tube(
        "Коллектор",
        [(0.02, 0.873, z), (0.14, 0.886, z), (0.193, 0.852, z), (0.231, 0.756, z), (0.326, 0.724, z)],
        0.032,
        iron,
    )
    tube(
        "Свечной провод",
        [(-0.283, 0.984, z), (-0.379, 0.981, z), (-0.41, 0.916, z), (-0.392, 0.912, -1.798)],
        0.008,
        red2,
        6,
    )
    disk("Свеча", (-0.283, 1.006, z), Y, 0.019, 0.058, rubber, 8)
box("Аккумулятор", (-0.544, 0.869, -1.65), (0.244, 0.24, 0.348), iron, 0.018)
box("Крышка аккумулятора", (-0.544, 0.999, -1.65), (0.265, 0.042, 0.361), black, 0.013)
box("Маркировка АКБ", (-0.544, 1.022, -1.65), (0.146, 0.008, 0.181), cream)
for z in [-1.59, -1.61, -1.66, -1.69]:
    box("Надпись АКБ", (-0.544, 1.028, z), (0.121, 0.004, 0.009), badge)
for i, col in enumerate((rubber, red2)):
    z = -1.532 - i * 0.236
    disk("Клемма", (-0.613, 1.03, z), Y, 0.026, 0.027, col, 10)
    tube(
        "Провод клеммы",
        [(-0.613, 1.037, z), (-0.668, 1.03, z), (-0.691, 0.977, z), (-0.68, 0.884, -1.756)],
        0.014,
        col,
    )
copper = rgb("Расширительный бачок", "c6b587", 0, 0.47)
for x, z in [(-0.541, -1.263), (0.607, -1.75)]:
    box("Бачок", (x, 0.891, z), (0.177, 0.214, 0.205), copper, 0.032, 2)
    disk("Крышка бачка", (x, 1.009, z), Y, 0.046, 0.034, badge, 10, 0.004)
    tube(
        "Трубка",
        [
            (x, 0.966, z + 0.062),
            (x, 0.99, z + 0.108),
            (x * 0.84, 0.98, z + 0.13),
            (x * 0.72, 0.821, z + 0.121),
        ],
        0.012,
        black2,
    )
tube(
    "Патрубок радиатора",
    [(0.594, 0.943, -1.928), (0.536, 0.949, -1.848), (0.187, 0.94, -1.82), (0.02, 0.868, -1.828)],
    0.032,
    rubber,
)
# Hand and item targeting volumes use small empties. No extra solids in the render.
anchor("CentreTray", (0, 1.155, 1.872), base, axis=True)
anchor("HatchTarget", (0, 1.173, 2.025), base, axis=True)

# Local product lighting, excluded from game. Edit in studio material-colour view.
opt = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
world = bpy.data.worlds.new("Небо  •  Студия")
sc.world = world
bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs[0].default_value = tint("d9e3f2")
bg.inputs[1].default_value = 0.46
sc.render.engine = "CYCLES"
sc.cycles.samples = 18
sc.cycles.max_bounces = 5
sc.cycles.transparent_max_bounces = 10
sc.cycles.use_denoising = True
sc.cycles.use_adaptive_sampling = True
sc.cycles.adaptive_threshold = 0.055
sc.render.resolution_x = 1440
sc.render.resolution_y = 920
sc.render.resolution_percentage = 100
sc.render.image_settings.file_format = "PNG"
sc.view_settings.view_transform = "AgX"
sc.view_settings.look = "AgX - Medium High Contrast"
sc.view_settings.exposure = -0.25


def light(name, p, at, watts, sz, color, sy):
    data = bpy.data.lights.new(name, "AREA")
    o = bpy.data.objects.new(name, data)
    studio.objects.link(o)
    o.location = P(p)
    o.rotation_euler = (P(at) - P(p)).to_track_quat("-Z", "Y").to_euler()
    data.energy = watts
    data.shape = "RECTANGLE"
    data.size = sz
    data.size_y = sy
    data.color = tint(color)[:3]
    o.hide_set(True)
    return o


light("Окно слева", (-3, 6.8, -3), (0, 1, 0), 690, 5.6, "fff2de", 3.3)
light("Окно справа", (3.7, 3.8, -2.5), (0, 1, 0), 560, 4.6, "dae8ff", 2.4)
light("Контровой свет", (1.7, 4.6, 4.4), (0, 0.95, 0.1), 990, 4.1, "ffedd2", 2.0)
light("Софтбокс", (-4.9, 2.7, 3.5), (0, 1.3, 1), 305, 5.9, "f5ffff", 1.8)
light("Полоса на стекле", (-1, 4.2, -6.2), (0, 0.88, -2), 210, 4.5, "ffead3", 0.48)
group(studio)
ground = box("Циклорама", (0, -0.076, 0), (200, 0.15, 200), rgb("Фон  /  Мел", "c7beb0", 0, 0.87))
ground.hide_set(True)
ground["preview"] = True


def cam(name, pos, target=(0, 1.035, 0), lens=62):
    c = bpy.data.cameras.new(name)
    ob = bpy.data.objects.new(name, c)
    studio.objects.link(ob)
    ob.location = P(pos)
    ob.rotation_euler = (P(target) - P(pos)).to_track_quat("-Z", "Y").to_euler()
    c.lens = lens
    c.clip_start = 0.025
    ob.hide_set(True)
    return ob


hero = cam("Путешествие  •  3/4", (-6.48, 3.75, -7.874), (0, 1.05, -0.095), 62)
end = cam("Сзади  •  3/4", (-6.3, 3.78, 7.59), (0, 1.1, 0.07), 61)
side = cam("Профиль", (-10.68, 2.34, -0.16), (0, 1.068, 0), 70)
face = cam("Деталь  •  Передок", (-2.431, 1.88, -4.66), (0, 1, -1.647), 50)
panel = cam("Деталь  •  Приборы", (-0.44, 1.602, -0.095), (-0.345, 1.25, -0.739), 27)
head_unit = cam("Деталь  •  Магнитола", (-0.098, 1.289, -0.164), (0.04, 1.122, -0.584), 46)
sc.camera = hero
sc.render.filepath = "//../../../dist/wagon/studio.png"
for ob in bpy.context.view_layer.objects:
    ob.select_set(False)
for scr in bpy.data.screens:
    for area in scr.areas:
        if area.type == "VIEW_3D":
            v = area.spaces.active
            v.clip_start = 0.015
            v.clip_end = 160
            v.overlay.show_overlays = False
            v.shading.type = "SOLID"
            v.shading.light = "STUDIO"
            v.shading.color_type = "MATERIAL"
            v.shading.show_cavity = True
            v.shading.cavity_type = "BOTH"
            v.shading.curvature_ridge_factor = 1.1
            v.shading.curvature_valley_factor = 1.1
            v.shading.show_shadows = True
            v.shading.shadow_intensity = 0.32
            v.lens = 60.0
            v.region_3d.view_distance = 7.65
            v.region_3d.view_location = P((0, 1.066, 0))
            v.region_3d.view_rotation = hero.rotation_euler.to_quaternion()
            v.region_3d.view_perspective = "PERSP"
bpy.context.view_layer.update()
print("Mesh objects:", len([x for x in sc.objects if x.type == "MESH"]))
if "FINISHED" not in bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE), compress=True):
    raise RuntimeError(f"Unable to save {SOURCE}")
if "tiny" in opt:
    sc.render.resolution_percentage = 63
    sc.cycles.samples = 6
if "final" in opt:
    sc.render.resolution_x = 1920
    sc.render.resolution_y = 1200
    sc.cycles.samples = 28
for label, camera in [
    ("hero", hero),
    ("rear", end),
    ("profile", side),
    ("face", face),
    ("panel", panel),
    ("stereo", head_unit),
]:
    if label not in opt:
        continue
    (ROOT / "dist/wagon").mkdir(parents=True, exist_ok=True)
    sc.camera = camera
    sc.render.filepath = str(ROOT / "dist" / "wagon" / ("studio-" + label + ".png"))
    bpy.ops.render.render(write_still=True)

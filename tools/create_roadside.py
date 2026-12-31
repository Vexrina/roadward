"""Restore the original roadside .blend files locally with Blender 5.1.

    blender -b --factory-startup --python-exit-code 1 --python tools/create_roadside.py

Pass -- pole pine bush scrub to select individual originals. Never replace
someone's local edits. Use export_roadside.py to update the game assets.
"""

import random
import sys
from math import cos, pi, sin, tau
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Vector

if not bpy.app.background:
    raise RuntimeError("Run via blender --background --factory-startup --python tools/create_roadside.py")
out = Path(__file__).resolve().parents[1] / "art/blender/roadside"
out.mkdir(exist_ok=True, parents=True)


def start(title, seed):
    global scene, rng, mats
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.name = title
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.length_unit = "METERS"
    scene.unit_settings.scale_length = 1
    mats = {}
    rng = random.Random(seed)


def group(name):
    global parent
    parent = bpy.data.collections.new(name)
    scene.collection.children.link(parent)


def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def paint(title, h):
    m = bpy.data.materials.new(name=title)
    rgb = tuple(lin(int(h[j : j + 2], 16) / 255) for j in (0, 2, 4)) + (1.0,)
    m.diffuse_color = rgb
    p = m.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value = rgb
    p.inputs["Roughness"].default_value = 0.84
    return m


def part(name, v, f, paints, pivot=None):
    if pivot is None:
        pivot = sum((Vector(p) for p in v), Vector()) / len(v)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([Vector(x) - Vector(pivot) for x in v], [], f)
    if not isinstance(paints, list):
        paints = [paints] * len(f)
    assert len(paints) == len(f)
    palette = list(dict.fromkeys(paints))
    for m in palette:
        mesh.materials.append(m)
    for poly, mat in zip(mesh.polygons, paints):
        poly.material_index = palette.index(mat)
    mesh.update()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    o = bpy.data.objects.new(name, mesh)
    parent.objects.link(o)
    o.location = pivot
    return o


def lathe(name, rows, n, material, p=(0, 0, 0), yaw=0, stagger=None):
    v = []
    f = []
    colors = []
    for j, row in enumerate(rows):
        z, r, *off = row
        dx, dy = off if len(off) > 0 else [0, 0]
        for i in range(n):
            angle = tau * i / n + yaw
            x, y = r * cos(angle) + dx, r * sin(angle) + dy
            v.append(Vector(p) + Vector((x, y, z + (stagger[j][i] if stagger else 0))))
    for j in range(len(rows) - 1):
        for i in range(n):
            k = j * n + i
            nxt = j * n + (i + 1) % n
            f.append((k, nxt, nxt + n, k + n))
            colors.append(material(i, j) if callable(material) else material)
    f.extend([tuple(reversed(range(n))), tuple(range(len(v) - n, len(v)))])
    colors.extend([colors[0], colors[-1]])
    return part(name, v, f, colors, p)


def bar(name, a, b, r, m, n=5, end=None):
    a = Vector(a)
    b = Vector(b)
    length = (b - a).length
    shape = lathe(name, [(0, r), (length, r if end is None else end)], n, m)
    shape.rotation_mode = "QUATERNION"
    shape.rotation_quaternion = (b - a).to_track_quat("Z", "Y")
    shape.location = a
    return shape


def box(name, at, dims, m, rotation=(0, 0, 0)):
    x, y, z = [u * 0.5 for u in dims]
    v = [(a, b, c) for a in [-x, x] for b in [-y, y] for c in [-z, z]]
    f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (1, 5, 7, 3), (0, 2, 6, 4)]
    o = part(name, v, f, m, (0, 0, 0))
    o.location = at
    o.rotation_euler = rotation
    return o


def finish(name, center, distance, yaw=-0.48, tilt=1.36):
    doc = out / (name + ".blend")
    if doc.exists():
        raise FileExistsError(doc)
    bpy.context.view_layer.update()
    for screen in bpy.data.screens:
        for a in screen.areas:
            if a.type != "VIEW_3D":
                continue
            v = a.spaces.active
            v.shading.color_type = "MATERIAL"
            v.shading.light = "STUDIO"
            v.shading.show_cavity = True
            v.shading.cavity_type = "BOTH"
            v.clip_start = 0.01
            v.clip_end = 350
            v.region_3d.view_distance = distance
            v.region_3d.view_location = (0, 0, center)
            v.region_3d.view_rotation = Euler((tilt, 0, yaw), "XYZ").to_quaternion()
            v.region_3d.view_perspective = "ORTHO"
    bpy.context.view_layer.active_layer_collection = bpy.context.view_layer.layer_collection.children[0]
    bpy.ops.object.select_all(action="DESELECT")
    scene.cursor.location = (0, 0, 0)
    print(
        doc,
        len(scene.objects),
        "parts",
        sum(len(o.data.loop_triangles) for o in scene.objects if o.type == "MESH"),
        "triangles",
    )
    if "FINISHED" not in bpy.ops.wm.save_as_mainfile(filepath=str(doc), compress=True):
        raise RuntimeError(f"Unable to save {doc}")


def pole():
    start("Дальняя дорога  •  Телеграфная опора", 747)
    group("01  •  Ствол и пропитка")
    tar = paint("Смола на комле", "403536")
    soot = paint("Отсыревшая смола", "52403b")
    wood = paint("Старая сосна", "956242")
    sun = paint("Выцветшее дерево", "ac7750")
    oak = paint("Сучки", "714731")
    cream = paint("Меловая полоса", "e6dcb9")
    rust = paint("Старая охра", "b05634")
    enamel = paint("Эмаль", "467a74")
    metal = paint("Воронёная сталь", "3a4040")
    iron = paint("Заржавевшее железо", "62514a")
    zinc = paint("Оцинковка", "adb9ab")
    glass = paint("Зелёный фарфор", "7eb4ac")
    glaze = paint("Фарфоровая кромка", "dcedd8")
    n = 9

    def bark(i, j):
        if j == 0:
            return tar if i % 3 else soot
        if j == 1:
            return cream if i != 2 else soot
        if j == 2:
            return rust
        if j == 4:
            return wood if i not in (2, 6) else sun
        return [wood, oak, wood, sun, wood, wood, oak, wood, sun][i]

    irregular = (
        [[0] * n]
        + [[rng.uniform(-0.027, 0.023) for _ in range(n)] for _ in range(3)]
        + [[rng.uniform(-0.51, 0.55) for _ in range(n)], [0] * n]
    )
    lathe(
        "Столб  •  7 м",
        [(-0.36, 0.16), (1.05, 0.148), (1.165, 0.146), (1.247, 0.146), (3.16, 0.124), (7, 0.097)],
        n,
        bark,
        yaw=0.085,
        stagger=irregular,
    )
    lathe("Колпак", [(0, 0.119), (0.067, 0.119), (0.096, 0.075)], 8, metal, (0, 0, 6.943))
    for i in range(7):
        a = tau * i / 7
        r = 0.139
        p = Vector((cos(a) * r, sin(a) * r, 1.3 + rng.uniform(0.36, 1.2)))
        q = Vector((-sin(a), cos(a), 0))
        part(
            "Скол волокон",
            [p - q * 0.019, p + q * 0.015 + Vector((0, 0, 0.2)), p + Vector((0, 0, -0.37))],
            [(0, 1, 2)],
            oak,
        )
    group("02  •  Траверса и крепёж")
    box("Перекладина  •  2,20 м", (0, -0.155, 6.42), (2.2, 0.143, 0.163), [oak, oak, wood, wood, sun, oak])
    box("Скоба траверсы", (0, -0.155, 6.42), (0.23, 0.149, 0.176), iron)
    lathe("Стяжка подкосов", [(0, 0.119), (0.105, 0.119)], 9, metal, (0, 0, 5.69), yaw=0.085)
    for s, side in [(-1, "Л"), (1, "П")]:
        bar(
            "Стальная подпорка " + side,
            (0.042 * s, -0.10, 5.729),
            (0.688 * s, -0.172, 6.414),
            0.034,
            metal,
            4,
        )
        box("Оковка " + side, (0.683 * s, -0.155, 6.42), (0.092, 0.161, 0.181), iron)
        bar("Болт " + side, (0.683 * s, -0.211, 6.42), (0.683 * s, -0.25, 6.42), 0.023, zinc, 6)
    group("03  •  Изоляторы")
    for s, side in [(-1, "Л"), (1, "П")]:
        p = (0.86 * s, -0.155, 6.48)
        lathe("Штырь " + side, [(0, 0.033), (0.13, 0.033)], 7, metal, p)
        lathe(
            "Изолятор " + side,
            [
                (0.087, 0.097),
                (0.117, 0.098),
                (0.172, 0.069),
                (0.18, 0.094),
                (0.211, 0.092),
                (0.252, 0.066),
                (0.278, 0.05),
                (0.317, 0.053),
                (0.347, 0.07),
                (0.37, 0.049),
            ],
            8,
            lambda i, j: glaze if j in (0, 3, 8) else glass,
            p,
        )
    group("04  •  Табличка")
    # Two-faced line tag, visible when returning along the verge.
    for sign in [-1, 1]:
        box("Рамка номера", (0, 0.14 * sign, 1.66), (0.185, 0.021, 0.263), cream)
        box("Эмалевая вставка", (0, 0.152 * sign, 1.66), (0.151, 0.012, 0.225), enamel)
        box("Знак линии", (0, 0.16 * sign, 1.71), (0.103, 0.012, 0.022), cream)
        box(
            "Знак линии",
            (0.004 * sign, 0.16 * sign, 1.66),
            (0.028, 0.012, 0.125),
            cream,
            (0, -sign * 0.50, 0),
        )
    group("05  •  Точки подвеса  •  сохранить имена")
    for side, x in [("L", -0.86), ("R", 0.86)]:
        anchor = bpy.data.objects.new("Wire_" + side, None)
        parent.objects.link(anchor)
        anchor.location = (x, -0.155, 6.8)
        anchor.empty_display_type = "SPHERE"
        anchor.empty_display_size = 0.047
        anchor.show_in_front = True
        anchor.show_name = True
    finish("pole", 3.42, 8.35, -0.4, 1.39)


def pine():
    start("Дальняя дорога  •  Сосна", 907)
    group("01  •  Ствол и сухие сучья")
    root = paint("Кора  •  низ", "584336")
    bark = paint("Кора  •  рыжая сосна", "95633e")
    light = paint("Кора  •  скол", "b8804f")
    dark = paint("Хвоя  •  тень", "23463f")
    deep = paint("Хвоя  •  глубина", "32594c")
    mid = paint("Хвоя  •  ветки", "446e56")
    mint = paint("Хвоя  •  молодой прирост", "5d8768")
    top = paint("Хвоя  •  солнечные концы", "809960")
    lathe(
        "Кора и вершина",
        [
            (-0.34, 0.274),
            (0.45, 0.213),
            (2, 0.171, 0.025, 0.02),
            (4.7, 0.117, -0.061, 0.014),
            (7.53, 0.036, 0.13, 0.012),
        ],
        7,
        lambda i, j: root if j < 2 and i % 3 else (light if i % 4 == 0 else bark),
    )
    for k in range(5):
        a = k * 2.39
        r = 0.44 + 0.082 * (k % 3)
        z = 1.54 + k * 0.225
        bar(
            f"Сухая ветка {k + 1}",
            (0, 0, z),
            (cos(a) * r, sin(a) * r, z + 0.162 + 0.24 * (k % 2)),
            0.067,
            root if k % 2 else bark,
            4,
            0.02,
        )
    # Deep interior around the irregular whorls.
    group("02  •  Внутренняя хвоя")
    lathe(
        "Сердцевина",
        [(2.26, 0.085), (2.87, 0.93), (4.51, 0.85), (6.12, 0.52), (7.66, 0.08, 0.105, 0)],
        7,
        lambda i, j: dark if j == 0 else deep,
    )

    def bough(tier, k, num, z, r, a, h, dx):
        # Drooping undersides and lifted tips, with a bright sloping crown.
        axis = Vector((cos(a), sin(a), 0))
        side = Vector((-sin(a), cos(a), 0))
        c = Vector((dx, 0, z + rng.uniform(-0.13, 0.14)))
        w = (pi / num) * r * rng.uniform(0.91, 1.14)
        r *= rng.uniform(0.83, 1.07)
        dz = rng.uniform(-0.15, 0.16)
        p = [
            (-0.09, 0, 0.03),
            (0.58, -0.9, 0.05),
            (0.97, -0.45, dz - 0.11),
            (1.04, 0.18, dz - 0.21),
            (0.79, 1.04, 0.1),
            (0.12, 0.75, 0.22),
            (0.23, -0.14, h),
            (0.70, 0.08, h * 0.37),
        ]
        verts = [c + axis * (x * r) + side * (y * w) + Vector((0, 0, u)) for x, y, u in p]
        faces = [(0, 1, 6), (1, 2, 7, 6), (2, 3, 7), (3, 4, 7), (4, 5, 6, 7), (5, 0, 6), (0, 5, 4, 3, 2, 1)]
        col = mid if k % 3 else deep
        if tier >= 3:
            col = mint if k % 3 else mid
        colors = [deep, col, mint if tier < 3 else top, mid if k % 2 else mint, col, deep, dark]
        part(f"Лапа {tier + 1}.{k + 1:02d}", verts, faces, colors, c)

    for tier, (z, r, n, h) in enumerate(
        [
            (2.57, 1.87, 7, 1.35),
            (3.46, 2.035, 7, 1.39),
            (4.47, 1.72, 6, 1.32),
            (5.38, 1.40, 6, 1.19),
            (6.22, 0.946, 5, 1.02),
        ]
    ):
        group(f"{tier + 3:02d}  •  Ярус {tier + 1}")
        for k in range(n):
            angle = tau * k / n + tier * 2.24 + rng.uniform(-0.12, 0.12)
            bough(tier, k, n, z, r, angle, h, (tier - 1) * 0.025)
    group("08  •  Верхушка")
    lathe(
        "Макушка",
        [(6.63, 0.085), (6.909, 0.714), (7.45, 0.335, 0.043, -0.043), (8.05, 0.015, 0.12, -0.06)],
        8,
        lambda i, j: deep if j == 0 else (mint if i % 3 else (mid if j == 1 else top)),
        (0.085, 0, 0),
        yaw=0.4,
        stagger=[
            [0] * 8,
            [rng.uniform(-0.22, 0.2) for _ in range(8)],
            [rng.uniform(-0.1, 0.1) for _ in range(8)],
            [0] * 8,
        ],
    )
    finish("pine", 3.9, 9.3, 0.52, 1.39)


def shrub(low):
    start("Дальняя дорога  •  " + ("Степной куст" if low else "Шиповник"), 317 if low else 218)
    group("01  •  Ветви")
    base = paint("Ветви", "79573c")
    deep = paint("Листья  •  глубина", "5f612f" if low else "405e3c")
    mid = paint("Листья  •  основные", "898744" if low else "5e783c")
    shine = paint("Листья  •  верх", "b1a454" if low else "88a048")
    light = paint("Листья  •  свет", "c4ae5e" if low else "a4b456")
    red = paint("Плоды", "e0783d")
    nodes = []
    total = 5 if low else 6
    for i in range(total):
        a = i * tau / total + rng.uniform(-0.22, 0.24)
        r = rng.uniform(0.33, 0.56)
        z = rng.uniform(0.18, 0.36) if low else rng.uniform(0.41, 0.78)
        p = Vector((r * cos(a), r * sin(a), z))
        nodes.append(p)
        if not low or i % 2 == 0:
            bar(f"Побег {i + 1:02d}", (0.06 * cos(a), 0.06 * sin(a), -0.09), p, 0.041, base, 4, 0.019)
    group("02  •  Листва")
    nodes.extend(
        [Vector((-0.155, 0.025, 0.295 if low else 0.882)), Vector((0.12, 0.087, 0.21 if low else 0.694))]
    )
    for i, c in enumerate(nodes):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1)
        bm.verts.ensure_lookup_table()
        bm.verts.index_update()
        scale = rng.uniform(0.76, 1.13)
        v = []
        for vert in bm.verts:
            p = vert.co
            fac = rng.uniform(0.83, 1.12) * scale
            v.append(
                c
                + Vector(
                    (
                        p.x * (0.51 if low else 0.422),
                        p.y * (0.38 if low else 0.418),
                        p.z * (0.308 if low else 0.445),
                    )
                )
                * fac
            )
        f = [tuple(q.index for q in face.verts) for face in bm.faces]
        colors = [
            (light if rng.random() < 0.28 else shine)
            if face.normal.z > 0.52
            else (deep if face.normal.z < -0.16 else mid)
            for face in bm.faces
        ]
        bm.free()
        part(f"Листва  •  {i + 1:02d}", v, f, colors, c)
    group("03  •  Сухоцветы" if low else "03  •  Плоды")
    for j in range(3 if low else 5):
        p = nodes[j]
        direction = Vector((p.x, p.y, 0)).normalized()
        if low:
            a = p + direction * 0.17
            b = a + direction * 0.23 + Vector((0, 0, 0.43))
            bar("Стебель", a, b, 0.012, base, 3, 0.009)
            bar("Семена", b, b + direction * 0.046 + Vector((0, 0, 0.121)), 0.031, light, 4, 0.012)
        else:
            c = p + direction * 0.33 + Vector((0, 0, 0.119))
            for q in [0, 1]:
                o = c + Vector((0.051 * q, 0.048 * q, -0.076 * q))
                v = [
                    o + Vector(d) * 0.063
                    for d in [(1, 0, 0), (0, 1, 0), (-1, 0, 0), (0, -1, 0), (0, 0, 1.19), (0, 0, -1.23)]
                ]
                part(
                    f"Плод {j * 2 + q + 1:02d}",
                    v,
                    [(i, (i + 1) % 4, t) for i in range(4) for t in (4, 5)],
                    red,
                )
    finish("scrub" if low else "bush", 0.33 if low else 0.61, 2.78, -0.67, 1.24)


factories = {"pole": pole, "pine": pine, "bush": lambda: shrub(False), "scrub": lambda: shrub(True)}
requested = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
for model in requested or factories:
    if model not in factories:
        raise ValueError(f"Unknown roadside model {model!r}")
    path = out / f"{model}.blend"
    if path.exists():
        print(f"Keep existing {path}")
    else:
        factories[model]()

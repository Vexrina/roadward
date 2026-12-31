"""Bake the locally editable wagon into a game-ready GLB with independent pivots.

Run with Blender 5.1 in background mode. Never save the authoring file during export.
"""

from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "art/blender/vehicle/wagon.blend"
OUTPUT = ROOT / "assets/vehicle/wagon.glb"
PARENTS = {
    "Frame": None,
    "Hood": "Frame",
    "Latch": "Hood",
    "Tailgate": "Frame",
    "Lift": "Tailgate",
    "FuelCap": "Frame",
    "Oil": "Frame",
    "HatchTarget": "Frame",
    "CentreTray": "Frame",
    "Steering": "Frame",
    "Cluster": "Frame",
    "Signals": "Cluster",
    "Stereo": "Frame",
    "Power": "Stereo",
    "Tuner": "Stereo",
    "Previous": "Stereo",
    "Display": "Stereo",
    "MediaTray": "Stereo",
    "CompactDisc": "MediaTray",
    "Cassette": "MediaTray",
}
GAUGES = ("Speed", "Rpm", "Fuel", "Oil", "Temperature", "Pressure")
for gauge in GAUGES:
    PARENTS["Gauge" + gauge] = "Cluster"
    PARENTS["Needle" + gauge] = "Gauge" + gauge
for index in range(4):
    PARENTS[f"Wheel{index}"] = PARENTS[f"Door{index}"] = "Frame"
    PARENTS[f"Handle{index}"] = PARENTS[f"Crank{index}"] = f"Door{index}"


def finish(mat):
    if not mat:
        raise ValueError("Assign a solid material to each wagon part")
    node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    base = node.inputs["Base Color"]
    if base.is_linked:
        raise ValueError(f"{mat.name}: use a solid Base Color")
    kind = mat.get("finish", "")
    if kind in {"Paint", "Lamp", "Window", "RearLens"}:
        return kind, tuple(mat.diffuse_color)
    if kind == "Dial":
        return kind, tuple(base.default_value)
    kind = "Metal" if node.inputs["Metallic"].default_value > 0.4 else "Trim"
    return kind, tuple(base.default_value)


class Batch:
    """One primitive per finish on a rigid assembly, with per-corner normals."""

    def __init__(self):
        self.vertices = []
        self.faces = []
        self.colors = []
        self.normals = []

    def append(self, mesh, transform, materials, kind):
        rotate = transform.to_3x3().inverted_safe().transposed()
        flipped = rotate.determinant() < 0
        mapping = {}
        corner_normals = mesh.corner_normals
        for face in mesh.polygons:
            slot, color = materials[face.material_index]
            if slot != kind:
                continue
            row = []
            for loop in reversed(face.loop_indices) if flipped else face.loop_indices:
                idx = mesh.loops[loop].vertex_index
                if idx not in mapping:
                    mapping[idx] = len(self.vertices)
                    self.vertices.append(transform @ mesh.vertices[idx].co)
                row.append(mapping[idx])
                self.normals.append((rotate @ corner_normals[loop].vector).normalized())
                self.colors.append(color)
            self.faces.append(row)

    def matches(self, other):
        # Allow floating-point roundoff from moving between wheel-local origins.
        return (
            self.faces == other.faces
            and self.colors == other.colors
            and len(self.vertices) == len(other.vertices)
            and all((a - b).length < 0.00001 for a, b in zip(self.vertices, other.vertices, strict=True))
            and all((a - b).length < 0.0001 for a, b in zip(self.normals, other.normals, strict=True))
        )

    def mesh(self, name, material, colored):
        result = bpy.data.meshes.new(name)
        result.from_pydata(self.vertices, [], self.faces)
        result.update()
        if colored:
            attr = result.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
            for item, color in zip(attr.data, self.colors, strict=True):
                item.color = color
        result.materials.append(material)
        for face in result.polygons:
            face.use_smooth = True
        result.normals_split_custom_set(self.normals)
        return result


def export(source, output):
    if not source.is_file():
        raise FileNotFoundError(f"Restore {source} from backup or run tools/create_wagon.py in Blender")
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    pivots = {obj.name: obj for obj in scene.objects if obj.get("pivot")}
    missing = PARENTS.keys() - pivots.keys()
    if missing:
        raise ValueError(f"Missing wagon pivots: {sorted(missing)}")
    for name, parent in PARENTS.items():
        if pivots[name].parent != pivots.get(parent):
            raise ValueError(f"Expected {name} under {parent}")
    # Export in the closed rest pose even if an artist was inspecting the engine.
    for name, obj in pivots.items():
        if name.startswith(("Door", "Wheel", "Needle")) or name in {
            "Hood",
            "Tailgate",
            "Steering",
            "FuelCap",
            "Tuner",
        }:
            obj.rotation_euler = (0, 0, 0)
    # Keep stamping on major panels. Sub-centimetre chamfers on fasteners
    # are useful in the .blend close-ups but cost more than the part in-game.
    for obj in scene.objects:
        for mod in obj.modifiers:
            if mod.type == "BEVEL":
                if mod.width < 0.011:
                    mod.show_viewport = False
                else:
                    mod.segments = 2 if mod.width >= 0.03 else 1
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    batches = {}
    surfaces = {}
    for part in scene.objects:
        if (
            part.type not in {"MESH", "FONT"}
            or part.get("preview")
            or part.hide_render
            or not part.visible_get()
        ):
            continue
        owner = part.parent
        while owner and owner.name not in pivots:
            owner = owner.parent
        if not owner:
            owner = pivots["Frame"]
        obj = part.evaluated_get(depsgraph)
        mesh = obj.to_mesh()
        transform = owner.matrix_world.inverted() @ obj.matrix_world
        slots = [finish(slot.material) for slot in obj.material_slots]
        for kind in sorted({s[0] for s in slots}):
            batch = batches.setdefault((owner.name, kind), Batch())
            batch.append(mesh, transform, slots, kind)
            if kind not in surfaces:
                if kind in {"Trim", "Metal", "Dial"}:
                    mat = bpy.data.materials.new(kind)
                    node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
                    node.inputs["Base Color"].default_value = (1, 1, 1, 1)
                    node.inputs["Roughness"].default_value = 0.36 if kind == "Metal" else 0.62
                    node.inputs["Metallic"].default_value = 0.46 if kind == "Metal" else 0.035
                else:
                    mat = next(
                        slot.material for slot in obj.material_slots if slot.material.get("finish") == kind
                    )
                surfaces[kind] = mat
        obj.to_mesh_clear()
    required = {
        ("Frame", "Paint"),
        ("Hood", "Paint"),
        ("Steering", "Trim"),
        ("Oil", "Trim"),
        ("Cluster", "Trim"),
        ("Signals", "Dial"),
        ("Stereo", "Trim"),
        ("Display", "Dial"),
        ("CompactDisc", "Trim"),
        ("Cassette", "Trim"),
    }
    for control in ("Power", "Tuner", "Previous", "MediaTray"):
        required.update({(control, "Trim"), (control, "Dial")})
    for gauge in GAUGES:
        required.update({("Gauge" + gauge, "Dial"), ("Needle" + gauge, "Dial")})
    for i in range(4):
        required.update({(f"Door{i}", "Window"), (f"Door{i}", "Paint"), (f"Wheel{i}", "Trim")})
    for owner, kind in sorted(required):
        if (owner, kind) not in batches or not batches[owner, kind].faces:
            raise ValueError(f"Missing visible {kind} geometry on {owner}")
    # The disposable export scene contains only pivots and their merged surfaces.
    clean = bpy.data.scenes.new("Wagon")
    for name, obj in pivots.items():
        obj.name = "Source_" + name
    rig = {}
    for name in sorted(pivots):
        rig[name] = bpy.data.objects.new(name, None)
        clean.collection.objects.link(rig[name])
    for name, obj in pivots.items():
        parent = obj.parent
        parent_name = parent.name.removeprefix("Source_") if parent else None
        if parent_name:
            rig[name].parent = rig[parent_name]
        # Preserve the cluster's rake and express each pointer in its own dial plane.
        rig[name].matrix_basis = (
            parent.matrix_world.inverted() @ obj.matrix_world if parent else obj.matrix_world
        )
    total = 0
    wheel_meshes = {}
    for (parent, kind), data in sorted(batches.items()):
        if not data.faces:
            continue
        name = kind + parent
        # Share identical front/rear wheel geometry while retaining all four
        # pivots. A manually edited wheel automatically gets a unique mesh.
        key = (kind, parent in ("Wheel0", "Wheel1"))
        match = wheel_meshes.get(key) if parent.startswith("Wheel") else None
        if match and data.matches(match[0]):
            mesh = match[1]
        else:
            mesh = data.mesh(name, surfaces[kind], kind in {"Trim", "Metal", "Dial"})
            if parent.startswith("Wheel"):
                wheel_meshes[key] = (data, mesh)
        total += len(mesh.loop_triangles)
        obj = bpy.data.objects.new(name, mesh)
        clean.collection.objects.link(obj)
        obj.parent = rig[parent]
    bpy.context.window.scene = clean
    bpy.context.view_layer.update()
    output.parent.mkdir(exist_ok=True, parents=True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(output),
        export_format="GLB",
        use_active_scene=True,
        export_animations=False,
        export_materials="EXPORT",
        export_vertex_color="ACTIVE",
        export_texcoords=False,
        export_yup=True,
        export_cameras=False,
        export_lights=False,
    )
    if "FINISHED" not in result:
        raise RuntimeError(f"Failed to write {output}")
    print(f"{output.name}: {total} triangles, {len(batches)} meshes, {output.stat().st_size} bytes")


if __name__ == "__main__":
    if not bpy.app.background:
        raise RuntimeError("Run via blender --background --factory-startup --python tools/export_wagon.py")
    export(SOURCE, OUTPUT)

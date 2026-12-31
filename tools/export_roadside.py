"""Run in Blender background mode. Bake editable parts into one flat-colour GLB per model.

blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/export_roadside.py -- pole pine bush scrub
"""
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[1]
MODELS = ("pole", "pine", "bush", "scrub")


def albedo(material):
    if not material:
        raise ValueError("Assign a solid material to every face of the model")
    if material.node_tree:
        for node in material.node_tree.nodes:
            if node.type == "BSDF_PRINCIPLED":
                color = node.inputs["Base Color"]
                if color.is_linked:
                    raise ValueError(f"{material.name}: expected a solid Base Color")
                return tuple(color.default_value[:3]) + (1.0,)
    return tuple(material.diffuse_color[:3]) + (1.0,)


def export(name):
    if name not in MODELS:
        raise ValueError(f"Unknown roadside model {name!r}")
    source = ROOT / "art" / "blender" / "roadside" / f"{name}.blend"
    if not source.is_file():
        raise FileNotFoundError(f"Restore {source} from backup or run tools/create_roadside.py in Blender")
    output = ROOT / "assets" / "roadside" / f"{name}.glb"
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    depsgraph = bpy.context.evaluated_depsgraph_get()
    vertices, faces, colors, anchors = [], [], [], {}
    for part in scene.objects:
        if part.name in ("Wire_L", "Wire_R"):
            anchors[part.name] = part.matrix_world.translation.copy()
        if part.type != "MESH" or part.hide_render or not part.visible_get():
            continue
        obj = part.evaluated_get(depsgraph)
        mesh = obj.to_mesh()
        offset = len(vertices)
        vertices.extend(obj.matrix_world @ v.co for v in mesh.vertices)
        palette = [albedo(slot.material) for slot in obj.material_slots]
        flip = obj.matrix_world.to_3x3().determinant() < 0
        for face in mesh.polygons:
            indices = tuple(i + offset for i in face.vertices)
            faces.append(indices[::-1] if flip else indices)
            colors.extend([palette[face.material_index]] * len(indices))
        obj.to_mesh_clear()
    if not faces or (name == "pole" and len(anchors) != 2):
        raise ValueError(f"{source.name}: missing geometry or wire anchors")
    # Work on an unsaved copy. Do not join the artist's parts or overwrite the .blend.
    bpy.ops.object.select_all(action="DESELECT")
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    attribute = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    for item, color in zip(attribute.data, colors, strict=True):
        item.color = color
    combined = bpy.data.objects.new("Model", mesh)
    scene.collection.objects.link(combined)
    combined.select_set(True)
    bpy.context.view_layer.objects.active = combined
    for label, point in anchors.items():
        scene.objects[label].name = "source_" + label
        anchor = bpy.data.objects.new(label, None)
        scene.collection.objects.link(anchor)
        anchor.location = point
        anchor.select_set(True)
    output.parent.mkdir(exist_ok=True, parents=True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(output), export_format="GLB", use_selection=True,
        export_animations=False, export_materials="NONE", export_vertex_color="ACTIVE",
        export_active_vertex_color_when_no_material=True, export_yup=True,
    )
    if "FINISHED" not in result:
        raise RuntimeError(f"Failed to write {output}")
    print(f"{output.name}: {len(mesh.loop_triangles)} triangles, {len(anchors)} anchors")


if __name__ == "__main__":
    if not bpy.app.background:
        raise RuntimeError("Run via blender --background --factory-startup --python tools/export_roadside.py")
    requested = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for model in requested or MODELS:
        export(model)

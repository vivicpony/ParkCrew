"""Generate deterministic vertical-slice greybox assets with Blender 5.2.

Run with Blender, not system Python:
  blender.exe --background --python tools/blender/build_vertical_slice_assets.py
"""

from __future__ import annotations

import math
from pathlib import Path

import bpy


PROJECT_ROOT = Path(__file__).resolve().parents[2]
SOURCE_PATH = PROJECT_ROOT / "art" / "source" / "vertical_slice_greybox.blend"
OUTPUT_DIR = PROJECT_ROOT / "art" / "generated" / "vertical_slice"


def reset_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for collection in list(bpy.data.collections):
        bpy.data.collections.remove(collection)


def material(name: str, rgba: tuple[float, float, float, float], *, metallic: float = 0.0):
    value = bpy.data.materials.new(name)
    value.diffuse_color = rgba
    value.metallic = metallic
    value.roughness = 0.62
    value.use_nodes = True
    principled = value.node_tree.nodes.get("Principled BSDF")
    if principled is not None:
        principled.inputs["Base Color"].default_value = rgba
        principled.inputs["Metallic"].default_value = metallic
        principled.inputs["Roughness"].default_value = 0.62
        principled.inputs["Alpha"].default_value = rgba[3]
    if rgba[3] < 1.0 and hasattr(value, "surface_render_method"):
        value.surface_render_method = "DITHERED"
    return value


MAT_NAVY = material("PC_Navy", (0.035, 0.08, 0.13, 1.0), metallic=0.25)
MAT_TEAL = material("PC_Teal", (0.05, 0.55, 0.58, 1.0), metallic=0.08)
MAT_GOLD = material("PC_Gold", (0.96, 0.63, 0.08, 1.0), metallic=0.18)
MAT_RED = material("PC_Red", (0.82, 0.12, 0.15, 1.0))
MAT_CREAM = material("PC_Cream", (0.92, 0.86, 0.69, 1.0))
MAT_CONCRETE = material("PC_Concrete", (0.43, 0.48, 0.48, 1.0))
MAT_GLASS = material("PC_Glass", (0.16, 0.58, 0.72, 0.72), metallic=0.1)
MAT_RUBBER = material("PC_Rubber", (0.025, 0.028, 0.03, 1.0))
MAT_WHITE = material("PC_White", (0.86, 0.9, 0.88, 1.0))


def collection(name: str):
    value = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(value)
    return value


def move_to_collection(obj, target) -> None:
    for owner in list(obj.users_collection):
        owner.objects.unlink(obj)
    target.objects.link(obj)


def cube(target, name, location, scale, mat, rotation=(0.0, 0.0, 0.0), bevel=0.08):
    bpy.ops.mesh.primitive_cube_add(location=location, rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    obj.scale = (scale[0] / 2.0, scale[1] / 2.0, scale[2] / 2.0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0.0:
        modifier = obj.modifiers.new("EdgeSoftness", "BEVEL")
        modifier.width = bevel
        modifier.segments = 2
    obj.data.materials.append(mat)
    move_to_collection(obj, target)
    return obj


def cylinder(target, name, location, radius, depth, mat, rotation=(0.0, 0.0, 0.0), vertices=16):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices,
        radius=radius,
        depth=depth,
        location=location,
        rotation=rotation,
    )
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(mat)
    move_to_collection(obj, target)
    return obj


def wheel(target, name, location, radius=0.32):
    return cylinder(
        target,
        name,
        location,
        radius,
        0.22,
        MAT_RUBBER,
        rotation=(math.radians(90.0), 0.0, 0.0),
        vertices=20,
    )


def build_pirate_ship():
    target = collection("pirate_ship")
    swing_assembly = bpy.data.objects.new("SwingAssembly", None)
    swing_assembly.location = (0.0, 0.0, 8.7)
    target.objects.link(swing_assembly)
    cube(target, "Platform", (0, 0, 0.35), (18, 12, 0.7), MAT_CONCRETE, bevel=0.18)
    for y in (-4.7, 4.7):
        cube(
            target,
            f"SupportLeft_{y:+.0f}",
            (-2.25, y, 4.7),
            (0.65, 0.8, 10.0),
            MAT_NAVY,
            rotation=(0.0, math.radians(-27.0), 0.0),
            bevel=0.12,
        )
        cube(
            target,
            f"SupportRight_{y:+.0f}",
            (2.25, y, 4.7),
            (0.65, 0.8, 10.0),
            MAT_NAVY,
            rotation=(0.0, math.radians(27.0), 0.0),
            bevel=0.12,
        )
    cylinder(
        target,
        "Pivot",
        (0, 0, 8.7),
        0.36,
        11.0,
        MAT_GOLD,
        rotation=(math.radians(90.0), 0.0, 0.0),
        vertices=24,
    )
    hull = cube(target, "ShipHull", (0, 0, 4.7), (13.5, 4.2, 2.2), MAT_RED, bevel=0.55)
    hull.scale.z = 0.72
    swing_parts = [hull]
    swing_parts.append(cube(target, "Deck", (0, 0, 5.75), (11.8, 3.7, 0.28), MAT_CREAM, bevel=0.1))
    for x in (-4.2, -1.4, 1.4, 4.2):
        swing_parts.append(cube(target, f"Seat_{x:+.1f}", (x, 0, 6.15), (1.9, 3.2, 0.62), MAT_NAVY, bevel=0.18))
    swing_parts.append(cylinder(target, "Mast", (0, 0, 8.0), 0.12, 5.3, MAT_GOLD, vertices=12))
    swing_parts.append(cube(target, "Sail", (0.55, 0, 8.6), (0.12, 0.15, 3.0), MAT_CREAM, bevel=0.02))
    for obj in swing_parts:
        obj.parent = swing_assembly
        obj.location.z -= 8.7
    cube(target, "ControlCabinet", (7.6, -4.6, 1.0), (1.0, 0.8, 2.0), MAT_TEAL, bevel=0.14)


def build_drink_kiosk():
    target = collection("drink_kiosk")
    cube(target, "Body", (0, 0, 1.55), (4.0, 3.0, 3.1), MAT_TEAL, bevel=0.18)
    cube(target, "Awning", (0, -1.72, 2.75), (4.5, 0.6, 0.28), MAT_GOLD, rotation=(math.radians(8), 0, 0))
    cube(target, "ServiceWindow", (0, -1.515, 1.75), (2.7, 0.08, 1.25), MAT_NAVY, bevel=0.04)
    cube(target, "Counter", (0, -1.72, 1.05), (3.2, 0.55, 0.18), MAT_CREAM, bevel=0.07)
    cube(target, "Roof", (0, 0, 3.25), (4.4, 3.4, 0.28), MAT_CREAM, bevel=0.12)


def build_toilet_block():
    target = collection("toilet_block")
    cube(target, "Building", (0, 0, 1.75), (12.0, 7.0, 3.5), MAT_WHITE, bevel=0.22)
    cube(target, "RoofBand", (0, 0, 3.45), (12.3, 7.3, 0.32), MAT_TEAL, bevel=0.12)
    for x in (-3.4, 3.4):
        cube(target, f"Door_{x:+.0f}", (x, -3.53, 1.2), (1.6, 0.12, 2.4), MAT_NAVY, bevel=0.05)
        cube(target, f"Sign_{x:+.0f}", (x, -3.62, 2.75), (0.65, 0.08, 0.65), MAT_GOLD, bevel=0.08)
    cube(target, "ServiceDoor", (0, 3.53, 1.2), (1.8, 0.12, 2.4), MAT_CONCRETE, bevel=0.05)


def build_workshop():
    target = collection("workshop")
    cube(target, "Building", (0, 0, 2.5), (20.0, 12.0, 5.0), MAT_CONCRETE, bevel=0.25)
    cube(target, "Roof", (0, 0, 5.05), (20.5, 12.5, 0.34), MAT_NAVY, bevel=0.15)
    cube(target, "VehicleDoor", (4.2, -6.03, 2.0), (6.2, 0.12, 4.0), MAT_NAVY, bevel=0.08)
    cube(target, "MainDoor", (-5.5, -6.04, 1.2), (1.8, 0.12, 2.4), MAT_TEAL, bevel=0.06)
    for x in (-6.0, -2.0, 2.0, 6.0):
        cube(target, f"Window_{x:+.0f}", (x, 6.03, 2.9), (2.2, 0.1, 1.1), MAT_GLASS, bevel=0.06)
    cube(target, "Sign", (-5.0, -6.15, 4.05), (5.2, 0.12, 0.75), MAT_GOLD, bevel=0.1)


def build_utility_cart():
    target = collection("utility_cart")
    cube(target, "Chassis", (0, 0, 0.48), (2.8, 1.35, 0.3), MAT_TEAL, bevel=0.14)
    cube(target, "CabFloor", (-0.55, 0, 0.78), (1.3, 1.25, 0.18), MAT_NAVY, bevel=0.08)
    cube(target, "CargoBed", (0.8, 0, 0.88), (1.2, 1.1, 0.28), MAT_CONCRETE, bevel=0.09)
    for x in (-1.0, -0.2):
        cube(target, f"Seat_{x:+.1f}", (x, 0, 1.1), (0.55, 1.0, 0.7), MAT_NAVY, bevel=0.16)
    for x in (-1.0, 1.0):
        for y in (-0.72, 0.72):
            wheel(target, f"Wheel_{x:+.0f}_{y:+.0f}", (x, y, 0.38))
    cube(target, "Roof", (-0.65, 0, 1.75), (1.65, 1.45, 0.14), MAT_CREAM, bevel=0.08)
    for x in (-1.35, 0.05):
        for y in (-0.56, 0.56):
            cylinder(target, f"RoofPost_{x:+.1f}_{y:+.1f}", (x, y, 1.32), 0.035, 0.9, MAT_NAVY, vertices=8)


def export_collection(target) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    objects = list(target.all_objects)
    for obj in objects:
        obj.select_set(True)
    if objects:
        bpy.context.view_layer.objects.active = objects[0]
    output_path = OUTPUT_DIR / f"{target.name}.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(output_path),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
    )


def main() -> None:
    reset_scene()
    build_pirate_ship()
    build_drink_kiosk()
    build_toilet_block()
    build_workshop()
    build_utility_cart()
    SOURCE_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE_PATH))
    for target in bpy.data.collections:
        export_collection(target)
    print(f"PARK CREW Blender assets written to {OUTPUT_DIR}")


if __name__ == "__main__":
    main()

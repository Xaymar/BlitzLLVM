#!/usr/bin/env python3
"""Writes the FBX models that tests/suite/blitz3d_scene.bb (section blitz3d_fbx) and tests/suite/blitz3d_models_pixels.bb (section blitz3d_fbx_pixels) load into tests/suite/models.

fbx_quad.fbx      A square (text) whose front looks to +z, with normals, coordinates, a material with a clamped picture (fbx_checker.bmp, the same 2 by 2
                  picture as obj_checker.bmp) and a node at x = 2.
fbx_quad_bin.fbx  The same square as a binary file.
fbx_rig.fbx       A skinned strip with two bones (the second at y = 1 moves to x = 1.5 over one second), a node that turns about y by 90 degrees, a
                  child of it at z = 1, a point light and a camera that are not turned.
fbx_zup.fbx       A file with z up: a node at z = 3 of the file, which is y = 3 after the axes are turned to y up, with a triangle.
fbx_bad.fbx       A binary file that ends in the middle.

Usage: generate_fbx_fixtures.py <output folder>
"""
import math
import struct
import sys
from pathlib import Path

SECOND = 46186158000  # KTime units of one second


class Array(list):
    """A list of numbers that is written as an array property: 'd' doubles, 'f' floats, 'i' 32-bit and 'l' 64-bit integers."""

    def __init__(self, kind, values):
        super().__init__(values)
        self.kind = kind


class LongArray(Array):
    def __init__(self, values):
        super().__init__("l", values)


class FloatArray(Array):
    def __init__(self, values):
        super().__init__("f", values)


def node(name, *props, children=None):
    return (name, list(props), children or [])


def p(name, type1, type2, flags, *values):
    return node("P", name, type1, type2, flags, *values)


# Text ######################################################################################################################################
def text_value(v):
    if isinstance(v, str):
        return '"' + v + '"'
    if isinstance(v, float):
        return repr(v)
    return str(v)


def text_node(out, n, depth):
    name, props, children = n
    tab = "\t" * depth
    arrays = [x for x in props if isinstance(x, Array)]
    scalars = [x for x in props if not isinstance(x, Array)]
    if arrays:
        values = arrays[0]
        out.append(f"{tab}{name}: *{len(values)} {{")
        out.append(f"{tab}\ta: " + ",".join(text_value(float(x) if values.kind in "df" else int(x)) for x in values))
        out.append(f"{tab}}}")
        return
    line = f"{tab}{name}: " + ", ".join(text_value(x) for x in scalars)
    if children or not scalars:
        out.append(line + " {")
        for c in children:
            text_node(out, c, depth + 1)
        out.append(f"{tab}}}")
    else:
        out.append(line)


def write_text(path, nodes):
    out = ["; FBX 7.4.0 project file", "; Written by tools/generate_fbx_fixtures.py", ""]
    for n in nodes:
        text_node(out, n, 0)
    path.write_text("\n".join(out) + "\n")


# Binary ####################################################################################################################################
def binary_prop(v):
    if isinstance(v, Array):
        data = struct.pack(f"<{len(v)}{ {'d': 'd', 'f': 'f', 'i': 'i', 'l': 'q'}[v.kind] }", *v)
        return v.kind.encode() + struct.pack("<III", len(v), 0, len(data)) + data
    if isinstance(v, str):
        # "Class::name" is written as "name\0\1Class" in binary files.
        if "::" in v:
            cls, rest = v.split("::", 1)
            v = rest + "\x00\x01" + cls
        data = v.encode("latin-1")
        return b"S" + struct.pack("<I", len(data)) + data
    if isinstance(v, float):
        return b"D" + struct.pack("<d", v)
    if isinstance(v, int):
        if -(2**31) <= v < 2**31:
            return b"I" + struct.pack("<i", v)
        return b"L" + struct.pack("<q", v)
    raise TypeError(v)


def binary_node(n, offset):
    name, props, children = n
    prop_bytes = b"".join(binary_prop(x) for x in props)
    head = 13 + len(name)
    body = bytearray()
    at = offset + head + len(prop_bytes)
    for c in children:
        data = binary_node(c, at)
        body += data
        at += len(data)
    if children:
        body += b"\x00" * 13
    end = offset + head + len(prop_bytes) + len(body)
    return struct.pack("<IIIB", end, len(props), len(prop_bytes), len(name)) + name.encode() + prop_bytes + bytes(body)


def write_binary(path, nodes):
    data = bytearray(b"Kaydara FBX Binary  \x00\x1a\x00" + struct.pack("<I", 7400))
    for n in nodes:
        data += binary_node(n, len(data))
    data += b"\x00" * 13
    path.write_bytes(bytes(data))


# Scenes ####################################################################################################################################
def header(up_axis=1, front_axis=2, front_sign=1):
    return [
        node("FBXHeaderExtension", children=[node("FBXHeaderVersion", 1003), node("FBXVersion", 7400)]),
        node("GlobalSettings", children=[
            node("Version", 1000),
            node("Properties70", children=[
                p("UpAxis", "int", "Integer", "", up_axis),
                p("UpAxisSign", "int", "Integer", "", 1),
                p("FrontAxis", "int", "Integer", "", front_axis),
                p("FrontAxisSign", "int", "Integer", "", front_sign),
                p("CoordAxis", "int", "Integer", "", 0),
                p("CoordAxisSign", "int", "Integer", "", 1),
                p("UnitScaleFactor", "double", "Number", "", 1.0),
                p("TimeMode", "enum", "", "", 6),
            ]),
        ]),
    ]


def geometry(gid, name, positions, polygons, normals=None, uvs=None, material=True):
    """A mesh: polygons are lists of position numbers; normals and uvs have one entry for each corner, in the order of the corners."""
    index = []
    for poly in polygons:
        index += poly[:-1] + [-poly[-1] - 1]
    children = [
        node("Vertices", Array("d", [c for pos in positions for c in pos])),
        node("PolygonVertexIndex", Array("i", index)),
        node("GeometryVersion", 124),
    ]
    layer = []
    if normals:
        children.append(node("LayerElementNormal", 0, children=[
            node("Version", 102), node("Name", ""),
            node("MappingInformationType", "ByPolygonVertex"), node("ReferenceInformationType", "Direct"),
            node("Normals", Array("d", [c for n in normals for c in n])),
        ]))
        layer.append(node("LayerElement", children=[node("Type", "LayerElementNormal"), node("TypedIndex", 0)]))
    if uvs:
        children.append(node("LayerElementUV", 0, children=[
            node("Version", 101), node("Name", "UVMap"),
            node("MappingInformationType", "ByPolygonVertex"), node("ReferenceInformationType", "IndexToDirect"),
            node("UV", Array("d", [c for uv in uvs for c in uv])),
            node("UVIndex", Array("i", list(range(len(uvs))))),
        ]))
        layer.append(node("LayerElement", children=[node("Type", "LayerElementUV"), node("TypedIndex", 0)]))
    if material:
        children.append(node("LayerElementMaterial", 0, children=[
            node("Version", 101), node("Name", ""),
            node("MappingInformationType", "AllSame"), node("ReferenceInformationType", "IndexToDirect"),
            node("Materials", Array("i", [0])),
        ]))
        layer.append(node("LayerElement", children=[node("Type", "LayerElementMaterial"), node("TypedIndex", 0)]))
    children.append(node("Layer", 0, children=[node("Version", 100)] + layer))
    return node("Geometry", gid, "Geometry::" + name, "Mesh", children=children)


def model(mid, name, kind="Mesh", translation=None, rotation=None):
    props = []
    if translation:
        props.append(p("Lcl Translation", "Lcl Translation", "", "A", *[float(x) for x in translation]))
    if rotation:
        props.append(p("Lcl Rotation", "Lcl Rotation", "", "A", *[float(x) for x in rotation]))
    return node("Model", mid, "Model::" + name, kind, children=[node("Version", 232), node("Properties70", children=props)])


def quad_scene():
    positions = [(-1, -1, 0), (1, -1, 0), (1, 1, 0), (-1, 1, 0)]
    objects = node("Objects", children=[
        geometry(1001, "quad", positions, [[0, 1, 2, 3]], normals=[(0, 0, 1)] * 4, uvs=[(0, 0), (1, 0), (1, 1), (0, 1)]),
        model(2001, "quad", translation=(2, 0, 0)),
        node("Material", 3001, "Material::textured", "", children=[
            node("Version", 102), node("ShadingModel", "phong"),
            node("Properties70", children=[
                p("DiffuseColor", "Color", "", "A", 1.0, 0.5, 0.25),
                p("SpecularColor", "Color", "", "A", 0.5, 0.5, 0.5),
                p("ShininessExponent", "Number", "", "A", 50.0),
            ]),
        ]),
        node("Texture", 4001, "Texture::checker", "", children=[
            node("Type", "TextureVideoClip"), node("Version", 202), node("TextureName", "Texture::checker"),
            node("Properties70", children=[p("WrapModeU", "enum", "", "", 1), p("WrapModeV", "enum", "", "", 1)]),
            node("FileName", "C:/somewhere/else/fbx_checker.bmp"), node("RelativeFilename", "fbx_checker.bmp"),
        ]),
    ])
    connections = node("Connections", children=[
        node("C", "OO", 2001, 0),
        node("C", "OO", 1001, 2001),
        node("C", "OO", 3001, 2001),
        node("C", "OP", 4001, 3001, "DiffuseColor"),
    ])
    return header() + [objects, connections]


def anim_curve(cid, times, values):
    # Linear keys (KeyAttrFlags 4 = linear interpolation).
    return node("AnimationCurve", cid, "AnimCurve::", "", children=[
        node("Default", 0.0),
        node("KeyVer", 4009),
        node("KeyTime", LongArray(times)),
        node("KeyValueFloat", FloatArray(values)),
        node("KeyAttrFlags", Array("i", [4])),
        node("KeyAttrDataFloat", FloatArray([0.0, 0.0, 0.0, 0.0])),
        node("KeyAttrRefCount", Array("i", [len(times)])),
    ])


def rig_scene():
    # The strip: two columns of vertices at y = 0, 1 and 2, from x = -0.5 to 0.5 (positions 0-5), faces along it.
    positions = [(-0.5, 0, 0), (0.5, 0, 0), (-0.5, 1, 0), (0.5, 1, 0), (-0.5, 2, 0), (0.5, 2, 0)]
    polygons = [[0, 1, 3, 2], [2, 3, 5, 4]]
    identity = [1.0, 0, 0, 0, 0, 1.0, 0, 0, 0, 0, 1.0, 0, 0, 0, 0, 1.0]
    bone_b_world = [1.0, 0, 0, 0, 0, 1.0, 0, 0, 0, 0, 1.0, 0, 0, 1.0, 0, 1.0]
    objects = node("Objects", children=[
        geometry(1001, "strip", positions, polygons, material=False),
        model(2001, "skin"),
        model(2002, "bone_a", "LimbNode"),
        model(2003, "bone_b", "LimbNode", translation=(0, 1, 0)),
        model(2004, "spinner", "Null"),
        model(2005, "tip", "Null", translation=(0, 0, 1)),
        model(2006, "lamp", "Light", translation=(0, 5, 0)),
        model(2007, "eye", "Camera", translation=(0, 0, 5)),
        node("NodeAttribute", 2101, "NodeAttribute::", "LimbNode", children=[node("TypeFlags", "Skeleton")]),
        node("NodeAttribute", 2102, "NodeAttribute::", "LimbNode", children=[node("TypeFlags", "Skeleton")]),
        node("NodeAttribute", 2106, "NodeAttribute::lamp_light", "Light", children=[
            node("Properties70", children=[p("LightType", "enum", "", "", 1), p("Color", "Color", "", "A", 1.0, 0.5, 0.25)]),
        ]),
        node("NodeAttribute", 2107, "NodeAttribute::eye_camera", "Camera", children=[
            node("Properties70", children=[p("NearPlane", "double", "Number", "", 0.5), p("FarPlane", "double", "Number", "", 500.0)]),
        ]),
        node("Deformer", 3001, "Deformer::skin", "Skin", children=[node("Version", 101), node("Link_DeformAcuracy", 50.0)]),
        node("Deformer", 3002, "SubDeformer::bone_a", "Cluster", children=[
            node("Version", 100),
            node("Indexes", Array("i", [0, 1, 2, 3])),
            node("Weights", Array("d", [1.0, 1.0, 0.5, 0.5])),
            node("Transform", Array("d", identity)),
            node("TransformLink", Array("d", identity)),
        ]),
        node("Deformer", 3003, "SubDeformer::bone_b", "Cluster", children=[
            node("Version", 100),
            node("Indexes", Array("i", [2, 3, 4, 5])),
            node("Weights", Array("d", [0.5, 0.5, 1.0, 1.0])),
            node("Transform", Array("d", identity)),
            node("TransformLink", Array("d", bone_b_world)),
        ]),
        node("AnimationStack", 4001, "AnimStack::move", "", children=[
            node("Properties70", children=[p("LocalStop", "KTime", "Time", "", SECOND), p("ReferenceStop", "KTime", "Time", "", SECOND)]),
        ]),
        node("AnimationLayer", 4002, "AnimLayer::base", ""),
        node("AnimationCurveNode", 4003, "AnimCurveNode::T", "", children=[
            node("Properties70", children=[p("d|X", "Number", "", "A", 0.0), p("d|Y", "Number", "", "A", 1.0), p("d|Z", "Number", "", "A", 0.0)]),
        ]),
        anim_curve(4004, [0, SECOND], [0.0, 1.5]),
        node("AnimationCurveNode", 4005, "AnimCurveNode::R", "", children=[
            node("Properties70", children=[p("d|X", "Number", "", "A", 0.0), p("d|Y", "Number", "", "A", 0.0), p("d|Z", "Number", "", "A", 0.0)]),
        ]),
        anim_curve(4006, [0, SECOND], [0.0, 90.0]),
    ])
    connections = node("Connections", children=[
        node("C", "OO", 2001, 0),
        node("C", "OO", 2002, 0),
        node("C", "OO", 2003, 2002),
        node("C", "OO", 2004, 0),
        node("C", "OO", 2005, 2004),
        node("C", "OO", 2006, 0),
        node("C", "OO", 2007, 0),
        node("C", "OO", 2101, 2002),
        node("C", "OO", 2102, 2003),
        node("C", "OO", 2106, 2006),
        node("C", "OO", 2107, 2007),
        node("C", "OO", 1001, 2001),
        node("C", "OO", 3001, 1001),
        node("C", "OO", 3002, 3001),
        node("C", "OO", 3003, 3001),
        node("C", "OO", 2002, 3002),
        node("C", "OO", 2003, 3003),
        node("C", "OO", 4002, 4001),
        node("C", "OO", 4003, 4002),
        node("C", "OO", 4005, 4002),
        node("C", "OP", 4003, 2003, "Lcl Translation"),
        node("C", "OP", 4004, 4003, "d|X"),
        node("C", "OP", 4005, 2004, "Lcl Rotation"),
        node("C", "OP", 4006, 4005, "d|Y"),
    ])
    return header() + [objects, connections]


def zup_scene():
    # Z up, the front along -y (what 3ds Max and Blender write): a node at z = 3 with a triangle that stands up along z.
    objects = node("Objects", children=[
        geometry(1001, "tri", [(0, 0, 0), (1, 0, 0), (0, 0, 1)], [[0, 1, 2]], material=False),
        model(2001, "up", translation=(0, 0, 3)),
    ])
    connections = node("Connections", children=[node("C", "OO", 2001, 0), node("C", "OO", 1001, 2001)])
    return header(up_axis=2, front_axis=1, front_sign=-1) + [objects, connections]


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 1
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    write_text(out / "fbx_quad.fbx", quad_scene())
    write_binary(out / "fbx_quad_bin.fbx", quad_scene())
    write_text(out / "fbx_rig.fbx", rig_scene())
    write_text(out / "fbx_zup.fbx", zup_scene())
    full = bytearray()
    full += b"Kaydara FBX Binary  \x00\x1a\x00" + struct.pack("<I", 7400)
    for n in quad_scene():
        full += binary_node(n, len(full))
    (out / "fbx_bad.fbx").write_bytes(bytes(full[: len(full) // 2]))
    # The picture of fbx_quad: blue at the top left, white at the top right, red at the bottom left, green at the bottom right.
    rows = b""
    for row in [[(255, 0, 0), (0, 255, 0)], [(0, 0, 255), (255, 255, 255)]]:  # Bottom row first.
        r = b"".join(bytes((b, g, red)) for red, g, b in row)
        rows += r + b"\x00" * ((4 - len(r) % 4) % 4)
    bmp = struct.pack("<2sIHHI", b"BM", 54 + len(rows), 0, 0, 54) + struct.pack("<IiiHHIIiiII", 40, 2, 2, 1, 24, 0, len(rows), 2835, 2835, 0, 0)
    (out / "fbx_checker.bmp").write_bytes(bmp + rows)
    return 0


if __name__ == "__main__":
    sys.exit(main())

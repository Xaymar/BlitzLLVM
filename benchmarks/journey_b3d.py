#!/usr/bin/env python3
"""
Converts the glTF-Binary models of the journey benchmarks (benchmarks/assets/journey) into Blitz3D .b3d files with their pictures
next to them, for the original Blitz3D, which cannot load glTF:

    python3 benchmarks/journey_b3d.py [--out DIR]   (default benchmarks/assets/journey_b3d, which git ignores)

journey.py runs it by itself when the original compiler runs a journey. A file is only made again when its .glb is newer.

The conversion does what BlitzLLVM's glTF loader (code_runtime/source/model_gltf.cpp) does, so that both draw the same model:
- x is mirrored (positions, normals, translations; a rotation (x, y, z, w) is kept as (w, -x, y, z), as BlitzLLVM keeps it), and two
  corners of every triangle change places;
- the picture of a material is texture layer 0 with flags 1 + 8 (+ 2 for blended, + 4 for masked materials), its colour the brush
  colour, its roughness the shininess, double sided materials fx 16; vertex colours fx 2;
- a texture transform is put into the coordinates; normals the file does not have are made from the faces;
- the animations follow each other (60 frames a second, the next starts one frame after the end of the one before); with more than
  one, <name>.seq lists the first and last frame of each, one line each, for ExtractAnimSeq.
What the original cannot have is left out: normal maps, morph targets, the second set of weights. The keys of an animation are taken
at every whole frame, as .b3d has only whole frames. Surfaces of more than 65535 vertices or triangles are split: the
original cannot have more vertices, and draws nothing of a surface with more triangles.

The skeleton of a skinned mesh hangs below the mesh, which is the top node and has the animation, as .b3d wants it, and its joints are where the inverse bind matrices of the file
put them; every joint has a key on every frame, so the animation decides where it is, as in BlitzLLVM.
Plain Python, no packages needed.
"""
import argparse
import bisect
import json
import math
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
FPS = 60
MAX_VERTS = 65535
MAX_TRIS = 65535

COMPONENTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
TYPES = {5120: ("b", 127.0), 5121: ("B", 255.0), 5122: ("h", 32767.0), 5123: ("H", 65535.0), 5125: ("I", None), 5126: ("f", None)}


class Glb:
    def __init__(self, path):
        data = open(path, "rb").read()
        magic, _, _ = struct.unpack_from("<III", data, 0)
        if magic != 0x46546C67:
            raise ValueError("%s is not glTF-Binary" % path)
        at, self.bin = 12, b""
        while at < len(data):
            size, kind = struct.unpack_from("<II", data, at)
            chunk = data[at + 8:at + 8 + size]
            if kind == 0x4E4F534A:
                self.j = json.loads(chunk)
            elif kind == 0x004E4942:
                self.bin = chunk
            at += 8 + size

    def view(self, index):
        v = self.j["bufferViews"][index]
        start = v.get("byteOffset", 0)
        return self.bin[start:start + v["byteLength"]], v.get("byteStride", 0)

    def accessor(self, index):
        """The values of an accessor as floats (normalized integers as 0 to 1) or integers, one list per element."""
        a = self.j["accessors"][index]
        if "sparse" in a:
            raise ValueError("sparse accessors are not supported")
        code, norm = TYPES[a["componentType"]]
        comps = COMPONENTS[a["type"]]
        count = a["count"]
        raw, stride = self.view(a["bufferView"])
        fmt = struct.Struct("<%d%s" % (comps, code))
        stride = stride or fmt.size
        offset = a.get("byteOffset", 0)
        if stride == fmt.size:
            rows = [list(r) for r in fmt.iter_unpack(raw[offset:offset + count * stride])]
        else:
            rows = [list(fmt.unpack_from(raw, offset + i * stride)) for i in range(count)]
        if a.get("normalized") and norm:
            return [[v / norm for v in r] for r in rows]
        return rows

    def image(self, index):
        img = self.j["images"][index]
        raw, _ = self.view(img["bufferView"])
        return raw, (".png" if img.get("mimeType") == "image/png" else ".jpg")


# Matrices of glTF: 4x4 lists of rows (m[row][column]), column vectors.
def identity():
    return [[1.0 if r == c else 0.0 for c in range(4)] for r in range(4)]


def column_major(v):
    """A matrix from 16 values in the column order of glTF."""
    return [[float(v[c * 4 + r]) for c in range(4)] for r in range(4)]


def matmul(a, b):
    return [[sum(a[r][k] * b[k][c] for k in range(4)) for c in range(4)] for r in range(4)]


def inverse(m):
    """The inverse of a 4x4 matrix (Gauss-Jordan with partial pivoting)."""
    a = [list(m[r]) + [1.0 if r == c else 0.0 for c in range(4)] for r in range(4)]
    for c in range(4):
        p = max(range(c, 4), key=lambda r: abs(a[r][c]))
        if abs(a[p][c]) < 1e-300:
            raise ValueError("a matrix that has no inverse")
        a[c], a[p] = a[p], a[c]
        d = a[c][c]
        a[c] = [v / d for v in a[c]]
        for r in range(4):
            if r != c and a[r][c] != 0.0:
                f = a[r][c]
                a[r] = [x - f * y for x, y in zip(a[r], a[c])]
    return [row[4:] for row in a]


def length(v):
    return math.sqrt(sum(c * c for c in v))


def compose(t, q, s):
    x, y, z, w = q
    r = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
         [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
         [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
    m = identity()
    for i in range(3):
        for j in range(3):
            m[i][j] = r[i][j] * s[j]
        m[i][3] = float(t[i])
    return m


def decompose(m):
    """The translation, rotation (x, y, z, w) and scale of a matrix of glTF, as BlitzLLVM's loader takes a node matrix apart."""
    t = [m[0][3], m[1][3], m[2][3]]
    cols = [[m[0][c], m[1][c], m[2][c]] for c in range(3)]
    s = [length(c) for c in cols]
    cols = [[v / l for v in c] if l > 1e-12 else [1.0 if k == i else 0.0 for k in range(3)] for i, (c, l) in enumerate(zip(cols, s))]
    det = (cols[0][0] * (cols[1][1] * cols[2][2] - cols[2][1] * cols[1][2]) - cols[1][0] * (cols[0][1] * cols[2][2] - cols[2][1] * cols[0][2])
           + cols[2][0] * (cols[0][1] * cols[1][2] - cols[1][1] * cols[0][2]))
    if det < 0:
        s[0] = -s[0]
        cols[0] = [-v for v in cols[0]]
    r = [[cols[c][i] for c in range(3)] for i in range(3)]
    tr = r[0][0] + r[1][1] + r[2][2]
    if tr > 0:
        S = math.sqrt(tr + 1) * 2
        q = [(r[2][1] - r[1][2]) / S, (r[0][2] - r[2][0]) / S, (r[1][0] - r[0][1]) / S, 0.25 * S]
    elif r[0][0] > r[1][1] and r[0][0] > r[2][2]:
        S = math.sqrt(1 + r[0][0] - r[1][1] - r[2][2]) * 2
        q = [0.25 * S, (r[0][1] + r[1][0]) / S, (r[0][2] + r[2][0]) / S, (r[2][1] - r[1][2]) / S]
    elif r[1][1] > r[2][2]:
        S = math.sqrt(1 + r[1][1] - r[0][0] - r[2][2]) * 2
        q = [(r[0][1] + r[1][0]) / S, 0.25 * S, (r[1][2] + r[2][1]) / S, (r[0][2] - r[2][0]) / S]
    else:
        S = math.sqrt(1 + r[2][2] - r[0][0] - r[1][1]) * 2
        q = [(r[0][2] + r[2][0]) / S, (r[1][2] + r[2][1]) / S, 0.25 * S, (r[1][0] - r[0][1]) / S]
    return t, normalized(q), s


def normalized(q):
    l = math.sqrt(sum(c * c for c in q))
    return [c / l for c in q] if l > 1e-12 else [0.0, 0.0, 0.0, 1.0]


def node_parts(node):
    if "matrix" in node:
        return decompose(column_major(node["matrix"]))
    return (list(node.get("translation", [0, 0, 0])), normalized(node.get("rotation", [0, 0, 0, 1])), list(node.get("scale", [1, 1, 1])))


def b3d_pos(t):
    return [-t[0], t[1], t[2]]


def b3d_rot(q):
    """A rotation of glTF (x, y, z, w) as BlitzLLVM keeps it, which is how .b3d stores it: (w, -x, y, z)."""
    return [q[3], -q[0], q[1], q[2]]


def slerp(a, b, t):
    dot = sum(x * y for x, y in zip(a, b))
    if dot < 0:
        b, dot = [-c for c in b], -dot
    if dot > 0.9995:
        return normalized([x + (y - x) * t for x, y in zip(a, b)])
    th = math.acos(min(1.0, dot))
    sa, sb = math.sin((1 - t) * th) / math.sin(th), math.sin(t * th) / math.sin(th)
    return [x * sa + y * sb for x, y in zip(a, b)]


# .b3d writing.
def chunk(tag, body):
    return tag.encode("ascii") + struct.pack("<i", len(body)) + body


def cstr(s):
    return s.encode("latin-1", "replace") + b"\0"


def floats(*v):
    return struct.pack("<%df" % len(v), *v)


def ints(*v):
    return struct.pack("<%di" % len(v), *v)


class Converter:
    def __init__(self, glb, base, outdir):
        self.g, self.j, self.base, self.outdir = glb, glb.j, base, outdir
        self.textures = []  # (file, flags)
        self.texture_of = {}
        self.brushes = []
        self.brush_of = {}
        self.nodes = self.j.get("nodes", [])
        self.parent = {}
        for i, n in enumerate(self.nodes):
            for c in n.get("children", []):
                self.parent[c] = i

    # Pictures and materials.
    def texture(self, image, flags, coords2):
        key = (image, flags, coords2)
        if key not in self.texture_of:
            raw, ext = self.g.image(image)
            name = "%s_%d%s" % (self.base, image, ext)
            path = os.path.join(self.outdir, name)
            if not os.path.isfile(path) or open(path, "rb").read() != raw:
                with open(path, "wb") as f:
                    f.write(raw)
            self.texture_of[key] = len(self.textures)
            self.textures.append((name, flags | (0x10000 if coords2 else 0)))
        return self.texture_of[key]

    def material(self, index):
        """Brush data and the base texture reference (texCoord, transform) of a material, as BlitzLLVM reads it."""
        if index is None:
            return {"color": [1, 1, 1, 1], "shine": 0.0, "fx": 0, "tex": -1, "coord": 0, "transform": None}
        m = self.j["materials"][index]
        pbr = m.get("pbrMetallicRoughness")
        color, rough, ref = [1, 1, 1, 1], 1.0, None
        if pbr is not None:
            color = list(pbr.get("baseColorFactor", [1, 1, 1, 1]))
            rough = pbr.get("roughnessFactor", 1.0)
            ref = pbr.get("baseColorTexture")
        mode = m.get("alphaMode", "OPAQUE")
        flags = 1 | 8 | (2 if mode == "BLEND" else 4 if mode == "MASK" else 0)
        if mode == "OPAQUE":
            color[3] = 1
        fx = (16 if m.get("doubleSided") else 0) | (1 if "KHR_materials_unlit" in m.get("extensions", {}) else 0)
        out = {"color": color, "shine": min(max(1 - rough, 0.0), 1.0), "fx": fx, "tex": -1, "coord": 0, "transform": None}
        if ref is not None:
            tex = self.j["textures"][ref["index"]]
            coord = ref.get("texCoord", 0)
            tt = ref.get("extensions", {}).get("KHR_texture_transform")
            if tt is not None:
                coord = tt.get("texCoord", coord)
                if any(k in tt for k in ("offset", "scale", "rotation")):
                    out["transform"] = (tt.get("offset", [0, 0]), tt.get("scale", [1, 1]), tt.get("rotation", 0.0))
            if "source" in tex:
                out["tex"] = tex["source"]
                out["flags"] = flags
                out["coord"] = coord
        return out

    def brush(self, mat_index, colored, split):
        key = (mat_index, colored, split)
        if key not in self.brush_of:
            m = self.material(mat_index)
            tex = self.texture(m["tex"], m["flags"], False) if m["tex"] >= 0 else -1
            # A split surface gets a brush of its own (a shininess the eye cannot tell apart), or LoadMesh puts the parts together again.
            shine = m["shine"] + split * 1e-4 if m["shine"] + split * 1e-4 <= 1 else m["shine"] - split * 1e-4
            self.brush_of[key] = len(self.brushes)
            self.brushes.append((m["color"], shine, m["fx"] | (2 if colored else 0), tex))
        return self.brush_of[key]

    # Geometry.
    def primitive(self, p):
        """Vertices (rows of position, normal, colour, uv, uv2, joints, weights) and triangles of a primitive, in Blitz3D space."""
        if p.get("mode", 4) != 4:
            return None
        at = p["attributes"]
        pos = [r[:3] for r in self.g.accessor(at["POSITION"])]
        count = len(pos)
        idx = [r[0] for r in self.g.accessor(p["indices"])] if "indices" in p else list(range(count))
        tris = [tuple(idx[i:i + 3]) for i in range(0, len(idx) // 3 * 3, 3)]
        tris = [t for t in tris if t[0] != t[1] and t[1] != t[2] and t[0] != t[2]]
        if "NORMAL" in at:
            nrm = [r[:3] for r in self.g.accessor(at["NORMAL"])]
        else:  # Made from the faces, as BlitzLLVM does (before the mirror, which does not change them but for the sign of x).
            nrm = [[0.0, 0.0, 0.0] for _ in range(count)]
            faces = []
            for a, b, c in tris:
                e = [pos[b][k] - pos[a][k] for k in range(3)]
                g = [pos[c][k] - pos[a][k] for k in range(3)]
                faces.append((e[1] * g[2] - e[2] * g[1], e[2] * g[0] - e[0] * g[2], e[0] * g[1] - e[1] * g[0]))
            for k in range(3):
                for t, f in zip(tris, faces):
                    n = nrm[t[k]]
                    n[0] += f[0]
                    n[1] += f[1]
                    n[2] += f[2]
            for n in nrm:
                l = length(n)
                if l > 1e-20:
                    n[0], n[1], n[2] = n[0] / l, n[1] / l, n[2] / l
        col = None
        if "COLOR_0" in at:
            col = self.g.accessor(at["COLOR_0"])
            if len(col[0]) == 3:
                col = [r + [1.0] for r in col]
        mat = self.material(p.get("material"))
        uvs = [[r[:2] for r in self.g.accessor(at["TEXCOORD_%d" % s])] if "TEXCOORD_%d" % s in at else None for s in (0, 1)]
        first = mat["coord"] if mat["tex"] >= 0 else 0
        primary = uvs[first] if first in (0, 1) and uvs[first] is not None else uvs[0]
        secondary = uvs[1 if first == 0 else 0]
        uv = [list(r) for r in primary] if primary is not None else [[0.0, 0.0] for _ in range(count)]
        uv2 = [list(r) for r in secondary] if secondary is not None else [list(r) for r in uv]
        if mat["transform"] and mat["tex"] >= 0 and primary is not None:
            (ox, oy), (sx, sy), rot = mat["transform"]
            cs, sn = math.cos(rot), math.sin(rot)
            uv = [[cs * (u * sx) - sn * (v * sy) + ox, sn * (u * sx) + cs * (v * sy) + oy] for u, v in uv]
        joints = weights = None
        if "JOINTS_0" in at and "WEIGHTS_0" in at:
            joints = self.g.accessor(at["JOINTS_0"])
            weights = self.g.accessor(at["WEIGHTS_0"])
        pos = [[-x, y, z] for x, y, z in pos]
        nrm = [[-x, y, z] for x, y, z in nrm]
        tris = [(a, c, b) for a, b, c in tris]  # The front of a face goes around the other way in Blitz3D.
        return {"pos": pos, "nrm": nrm, "col": col, "uv": uv, "uv2": uv2, "two": secondary is not None, "joints": joints, "weights": weights,
                "tris": tris, "material": p.get("material")}

    def mesh_parts(self, mesh_index):
        """The primitives of a mesh, cut into parts of at most 65535 vertices and triangles each: (primitive, vertex map, triangles) lists."""
        parts, current, used, used_tris = [], [], 0, 0
        for p in self.j["meshes"][mesh_index]["primitives"]:
            prim = self.primitive(p)
            if prim is None or not len(prim["tris"]):
                continue
            # Triangles in order, a new part whenever the vertices or the triangles would pass the limit.
            remap, tris = {}, []
            for t in prim["tris"]:
                new = sum(1 for v in t if v not in remap)
                if used + len(remap) + new > MAX_VERTS or used_tris + len(tris) + 1 > MAX_TRIS:
                    if tris:
                        current.append((prim, remap, tris))
                    parts.append(current)
                    current, used, used_tris, remap, tris = [], 0, 0, {}, []
                for v in t:
                    if v not in remap:
                        remap[v] = len(remap)
                tris.append(t)
            if tris:
                current.append((prim, remap, tris))
                used += len(remap)
                used_tris += len(tris)
        if current:
            parts.append(current)
        return parts

    def mesh_chunk(self, part, split, bones=None):
        """A MESH chunk of a part. bones (joint index -> list) collects the weights of the vertices for the BONE chunks."""
        colored = any(prim["col"] is not None for prim, _, _ in part)
        two = any(prim["two"] for prim, _, _ in part)
        flags = 1 | (2 if colored else 0)
        sets = 2 if two else 1
        verts, body_tris, base = [], [], 0
        for prim, remap, tris in part:
            order = sorted(remap, key=remap.get)
            for v in order:
                row = list(prim["pos"][v]) + list(prim["nrm"][v])
                if colored:
                    row += list(prim["col"][v]) if prim["col"] is not None else [1, 1, 1, 1]
                row += list(prim["uv"][v])
                if two:
                    row += list(prim["uv2"][v])
                verts.append(floats(*row))
                if bones is not None and prim["joints"] is not None:
                    w = prim["weights"][v]
                    total = float(sum(w))
                    for k in range(4):
                        if w[k] > 0 and total > 0:
                            bones.setdefault(int(prim["joints"][v][k]), []).append((base + remap[v], float(w[k] / total)))
            b = self.brush(prim["material"], prim["col"] is not None, split)
            body_tris.append(chunk("TRIS", ints(b) + b"".join(ints(*(base + remap[v] for v in t)) for t in tris)))
            base += len(remap)
        vrts = chunk("VRTS", ints(flags, sets, 2) + b"".join(verts))
        return chunk("MESH", ints(-1) + vrts + b"".join(body_tris))

    # Nodes.
    def static_node(self, index):
        n = self.nodes[index]
        t, q, s = node_parts(n)
        body = cstr(n.get("name", "node%d" % index)) + floats(*b3d_pos(t)) + floats(*s) + floats(*b3d_rot(q))
        children = b""
        if "mesh" in n:
            parts = self.mesh_parts(n["mesh"])
            for i, part in enumerate(parts):
                if i == 0:
                    body += self.mesh_chunk(part, 0)
                else:  # Further parts as children without a transform of their own.
                    children += chunk("NODE", cstr("part%d" % i) + floats(0, 0, 0, 1, 1, 1, 1, 0, 0, 0) + self.mesh_chunk(part, i))
        for c in n.get("children", []):
            children += chunk("NODE", self.static_node(c))
        return body + children

    def animations(self):
        """Every animation as (start frame, end frame, {(node, path): sampler}), one after the other."""
        out, start = [], 0
        for a in self.j.get("animations", []):
            channels, duration = {}, 0.0
            for ch in a["channels"]:
                target = ch["target"]
                if "node" not in target or target["path"] not in ("translation", "rotation", "scale"):
                    continue
                smp = a["samplers"][ch["sampler"]]
                times = [r[0] for r in self.g.accessor(smp["input"])]
                values = self.g.accessor(smp["output"])
                interp = smp.get("interpolation", "LINEAR")
                if interp == "CUBICSPLINE":  # In-tangent, value, out-tangent per key: the values only.
                    values = values[1::3]
                channels[(target["node"], target["path"])] = (times, values, interp)
                duration = max(duration, float(times[-1]))
            if not channels:
                continue
            end = start + int(round(duration * FPS))
            out.append((start, end, channels))
            start = end + 1
        return out

    @staticmethod
    def sample(channel, t, path):
        times, values, interp = channel
        if t <= times[0]:
            return list(values[0])
        if t >= times[-1]:
            return list(values[-1])
        i = bisect.bisect_right(times, t) - 1
        a, b = list(values[i]), list(values[i + 1])
        if interp == "STEP":
            return a
        f = (t - times[i]) / max(times[i + 1] - times[i], 1e-9)
        if path == "rotation":
            return slerp(normalized(a), normalized(b), f)
        return [x + (y - x) * f for x, y in zip(a, b)]

    def skinned(self, mesh_node):
        """A model with a skin: the mesh at the top, the tree of nodes with the joints below it."""
        skin = self.j["skins"][self.nodes[mesh_node]["skin"]]
        joints = skin["joints"]
        ibm = [column_major(r) for r in self.g.accessor(skin["inverseBindMatrices"])] if "inverseBindMatrices" in skin else None
        bind_world = {j: (inverse(ibm[k]) if ibm is not None else None) for k, j in enumerate(joints)}
        bones = {}
        parts = self.mesh_parts(self.nodes[mesh_node]["mesh"])
        if len(parts) != 1:
            raise ValueError("a skinned mesh of more than 65535 vertices or triangles")
        mesh = self.mesh_chunk(parts[0], 0, bones)
        anims = self.animations()
        frames = anims[-1][1] if anims else 0

        # The nodes that the joints hang from: every top node with a joint below it.
        def has_joint(i):
            return i in bind_world or any(has_joint(c) for c in self.nodes[i].get("children", []))

        roots = [i for i in range(len(self.nodes)) if i not in self.parent and has_joint(i)]

        def emit(i, parent_world):
            n = self.nodes[i]
            t, q, s = node_parts(n)
            rest = compose(t, q, s)
            if bind_world.get(i) is not None:
                local = matmul(inverse(parent_world), bind_world[i])
                lt, lq, ls = decompose(local)
                world = bind_world[i]
            else:
                lt, lq, ls = t, q, s
                world = matmul(parent_world, rest)
            body = cstr(n.get("name", "node%d" % i)) + floats(*b3d_pos(lt)) + floats(*ls) + floats(*b3d_rot(lq))
            if i in bind_world:
                k = joints.index(i)
                body += chunk("BONE", b"".join(ints(v) + floats(w) for v, w in bones.get(k, [])))
            if anims:
                keys, prev = [], None
                for start, end, channels in anims:
                    for f in range(start, end + 1):
                        time = (f - start) / FPS
                        kt = self.sample(channels[(i, "translation")], time, "translation") if (i, "translation") in channels else t
                        kq = normalized(self.sample(channels[(i, "rotation")], time, "rotation")) if (i, "rotation") in channels else q
                        ks = self.sample(channels[(i, "scale")], time, "scale") if (i, "scale") in channels else s
                        r = b3d_rot(kq)
                        if prev is not None and sum(x * y for x, y in zip(prev, r)) < 0:
                            r = [-c for c in r]
                        prev = r
                        keys.append(ints(f) + floats(*b3d_pos(kt)) + floats(*ks) + floats(*r))
                body += chunk("KEYS", ints(7) + b"".join(keys))
            for c in n.get("children", []):
                body += chunk("NODE", emit(c, world))
            return body

        skin_body = cstr(self.nodes[mesh_node].get("name", "skin")) + floats(0, 0, 0, 1, 1, 1, 1, 0, 0, 0) + mesh
        if anims:
            skin_body += chunk("ANIM", ints(0, frames) + floats(FPS))
        for r in roots:
            skin_body += chunk("NODE", emit(r, identity()))
        return chunk("NODE", skin_body), [(a[0], a[1]) for a in anims]

    def convert(self):
        scene = self.j.get("scenes", [{}])[self.j.get("scene", 0)] if self.j.get("scenes") else {}
        tops = scene.get("nodes", [i for i in range(len(self.nodes)) if i not in self.parent])
        skinned = [i for i, n in enumerate(self.nodes) if "skin" in n and "mesh" in n]
        seqs = []
        if skinned:
            if len(skinned) > 1:
                raise ValueError("more than one skinned mesh")
            # The skinned mesh is the top node, with the animation on it: Animate on what LoadAnimMesh returns moves the bones.
            root, seqs = self.skinned(skinned[0])
        else:
            body = b"".join(chunk("NODE", self.static_node(i)) for i in tops)
            root = chunk("NODE", cstr("ROOT") + floats(0, 0, 0, 1, 1, 1, 1, 0, 0, 0) + body)
        texs = chunk("TEXS", b"".join(cstr(name) + ints(flags, 2) + floats(0, 0, 1, 1, 0) for name, flags in self.textures)) if self.textures else b""
        brus = b""
        if self.brushes:
            brus = chunk("BRUS", ints(1) + b"".join(cstr("brush%d" % i) + floats(*color) + floats(shine) + ints(1, fx, tex)
                                                     for i, (color, shine, fx, tex) in enumerate(self.brushes)))
        return chunk("BB3D", ints(1) + texs + brus + root), seqs


def convert_file(src, outdir):
    base = os.path.splitext(os.path.basename(src))[0]
    data, seqs = Converter(Glb(src), base, outdir).convert()
    with open(os.path.join(outdir, base + ".b3d"), "wb") as f:
        f.write(data)
    seq = os.path.join(outdir, base + ".seq")
    if len(seqs) > 1:
        with open(seq, "w") as f:
            f.write("".join("%d %d\n" % s for s in seqs))
    elif os.path.exists(seq):
        os.remove(seq)


def convert_all(srcdir, outdir, quiet=False):
    """Converts every .glb in srcdir that is newer than its .b3d (or this script). Returns how many were made."""
    os.makedirs(outdir, exist_ok=True)
    made = 0
    script = os.path.getmtime(os.path.abspath(__file__))
    for name in sorted(os.listdir(srcdir)):
        if not name.endswith(".glb"):
            continue
        src = os.path.join(srcdir, name)
        dst = os.path.join(outdir, name[:-4] + ".b3d")
        if os.path.isfile(dst) and os.path.getmtime(dst) >= max(os.path.getmtime(src), script):
            continue
        if not quiet:
            print("b3d        %s" % name[:-4])
        convert_file(src, outdir)
        made += 1
    return made


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--src", default=os.path.join(HERE, "assets", "journey"))
    p.add_argument("--out", default=os.path.join(HERE, "assets", "journey_b3d"))
    p.add_argument("files", nargs="*", help="only these .glb files")
    a = p.parse_args()
    if a.files:
        os.makedirs(a.out, exist_ok=True)
        for f in a.files:
            convert_file(f, a.out)
    else:
        print("%d converted" % convert_all(a.src, a.out))


if __name__ == "__main__":
    sys.exit(main())

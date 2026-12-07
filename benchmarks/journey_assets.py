#!/usr/bin/env python3
"""
Makes the models of the journey benchmarks in benchmarks/assets/journey/ from their sources (glTF-Binary files under CC0 or CC-BY, see
CREDITS.md there), so that where they came from and what was changed stays on record:

    python3 benchmarks/journey_assets.py [--cache DIR]

Every file is downloaded (or taken from --cache), checked against its SHA-256, and packed again. Poly Haven models (CC0) come as glTF
with separate files at 1k: they are packed into one glTF-Binary file, with the ambient occlusion of their ARM picture multiplied into
the colour (the loader has no occlusion layer) and the alpha picture of cut-out leaves put into the colour as its alpha; the
roughness and metal pictures and the tangents are left out. The SHA-256 of a Poly Haven model is of all its files, in name order.
- nodes whose name ends in "_collider" (the invisible collision shapes of the Polygonal Mind scenes) are dropped from the scene;
- pictures without transparency become JPEG (quality 88), pictures with it stay PNG; pictures over --max-size are scaled down;
- the binary chunk is written again with only what is still used.
Needs Pillow.
"""
import argparse
import hashlib
import io
import json
import os
import struct
import sys
import urllib.request

from PIL import Image, ImageChops

KHRONOS = "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/%s/glTF-Binary/%s.glb"
POLYGONAL = "https://raw.githubusercontent.com/ToxSam/cc0-models-Polygonal-Mind/main/projects/%s/%s.glb"
POLYHAVEN = "polyhaven:%s"

# name in assets/journey: (url, sha256 of the download)
SOURCES = {
    "cesiumman.glb": (KHRONOS % ("CesiumMan", "CesiumMan"), "b7001eaeea8254bd44773bcd247e78696d94169388fbb2a1800fc69434e777d9"),
    "fox.glb": (KHRONOS % ("Fox", "Fox"), "d97044e701822bac5a62696459b27d7b375aada5de8574ed4362edbba94771f7"),
    "chair.glb": (KHRONOS % ("SheenChair", "SheenChair"), "f0af2a2b102d28d540236306ae19f8fb36842df76bd38cf76f063f9bd2853399"),
    "table.glb": (POLYGONAL % ("medieval-fair", "Table_Dinner"), "a72c8cb94dc08ef8d9a55e8720834a1164474953f1ac9d391adcf9d09d45aaa3"),
    "barrel.glb": (POLYGONAL % ("medieval-fair", "Barrel"), "20644c510116cbf771e1b0b4907f56febbb90b979640835db6778cc06eec2dd8"),
    "smallbarrel.glb": (POLYGONAL % ("medieval-fair", "SmallBarrel_Art"), "7ee5eb34d155badc3d9e102b19afb19ee060d39b23c40782f90694e1f581977b"),
    "beer.glb": (POLYGONAL % ("medieval-fair", "Beer"), "f2054137a543c6dfad4e8de4a565161aeb1fa39b71061925ff330c9286993c31"),
    "booth_food2.glb": (POLYGONAL % ("medieval-fair", "Booth_Food02"), "4741bc3f3d09ddb8b1891bce89c356a5ab6dbfc11166ddb2ae4b3e5bae5c9b62"),
    "booth_wear.glb": (POLYGONAL % ("medieval-fair", "Booth_Wearables"), "3a7258777a7860a3e54525c2f7f100e8a818d80020aca8409775998fbdde2cb2"),
    "booth_game.glb": (POLYGONAL % ("medieval-fair", "Booth_Pretzelgame"), "8729477e1b9df34fb1508a1dcac4576823604fced061440d895c9fa9b8ffe577"),
    "tavern.glb": (POLYGONAL % ("medieval-fair", "Tabern"), "cd6c251804f3709fc7b164b1359dc47e2893da9f20f215daff6f47a1b4bd4704"),
    "cart.glb": (POLYGONAL % ("medieval-fair", "Cart"), "cb48070abb0689307030cef9e593e4522a34972547caa058a83238df475d078b"),
    "lamp.glb": (POLYGONAL % ("medieval-fair", "Lamp"), "fa3b52daa6cd78b12007f151d0ccf65a9af855cced148231e904b979e463b3dc"),
    "flags.glb": (POLYGONAL % ("medieval-fair", "Fair_Flags_Line"), "4029b96a1c00b726ed90fa05f022c63f25f6f39841050f16e8ae5f95c2b336f6"),
    "signpost.glb": (POLYGONAL % ("medieval-fair", "SignPost"), "4c42d4de672e60530edcd9c6384f4c569ff7049fa995da7839753de236a50681"),
    "tree1.glb": (POLYGONAL % ("MomusPark", "Tree_01_Art"), "756f75df0bbb0f048243fee8a10e845fe50eb25397cf4df8536a8724fb4826b6"),
    "tree2.glb": (POLYGONAL % ("MomusPark", "Tree_02_Art"), "f263e9abbb91e04f00f485fe53e787c457a97182d98146753e1c6c2359c23448"),
    "tree3.glb": (POLYGONAL % ("MomusPark", "Tree_03_Art"), "5aca2bfbaa1f538d487978a2143396ad1cd5441d9e2f769736c83da9a2dfe87b"),
    "bush1.glb": (POLYGONAL % ("MomusPark", "Bush_01_Art"), "66d5e16f58e5d678c17348b1644958b0234b70d73c6efeb06acef352b1919b92"),
    "bush2.glb": (POLYGONAL % ("MomusPark", "Bush_02_Art"), "da9b3c2c29c19aedf4a4014e64b5bab92cecf7cdbdf05d2e307e7dc137bcb40b"),
    "rock.glb": (POLYGONAL % ("MomusPark", "Rock_01_Art"), "3003d0f33d1596dd8abfc206bbc294f4b416e69162997050f68edaf29e912ef8"),
    "log.glb": (POLYGONAL % ("MomusPark", "Log_01_Art"), "f82af725a3e5ae768854a7f99ed041af9f1e95d005d0059aab03afe052ebc6a6"),
    "mushroom.glb": (POLYGONAL % ("MomusPark", "Mushroom_01_Art"), "70136347eacdd7aeb7a3b8d918a7f4354b6039b06911c7f8c8065c7c8747ed70"),
    "flower.glb": (POLYGONAL % ("MomusPark", "Flower_01_a"), "bb8d01a2af01b0969acfedbbbc0dd55ead3bcd5b951afdd75952c326ff1ef5fb"),
    "root.glb": (POLYGONAL % ("MomusPark", "Root_01_Art"), "3b8ed2659854128765a51c5fed63cb850bcc989b867be9cb89381f348dfe7573"),
    "column.glb": (POLYGONAL % ("tomb-chaser-1", "Column_Art"), "f35480667444f32169a2bbfce55ce1602c76130bf66c602d95159422b56e51dc"),
    "jar1.glb": (POLYGONAL % ("tomb-chaser-1", "Jar01_Art"), "fab41072c0e40f9a2f0160468e7d2e89a23eb515d52678e140e622e8d39cf921"),
    "jar2.glb": (POLYGONAL % ("tomb-chaser-1", "Jar02_Art"), "d4fc9f026269b2e69a84bcfe8f443ee1b28020221612278e530b910aa7ca7efb"),
    "door.glb": (POLYGONAL % ("tomb-chaser-1", "Door_Art"), "45a5ec8b64f832788ff01aeff681d90232f24fd468d46bb2aa701f7f9185a5b0"),
    "coins.glb": (POLYGONAL % ("tomb-chaser-1", "Coins_Art"), "e2f05627dd84a155505c7617aa02b3835ca9cd7cc253102a64aca39112b70879"),
    "gem.glb": (POLYGONAL % ("tomb-chaser-1", "Gem01_Art"), "a6bd04ae89b0458cd3d686e34ce0e43bb7dfd422374e755c010ac25e1d2f1cd9"),
    # Poly Haven (CC0): scanned plants, trees and rocks with normal maps.
    "ph_fern.glb": (POLYHAVEN % "fern_02", "1c4a5fecf63479bc962db0e9b8e8ad40289cb6b0950dfa24333477e8f00dae74"),
    "ph_shrub2.glb": (POLYHAVEN % "shrub_02", "f1ca948550e40dff35d5eca4cc2fcfafde0b43d16dd909d4af772f4e90382193"),
    "ph_shrub4.glb": (POLYHAVEN % "shrub_04", "a467a5a0a6e9e776e882ec72819c61da37e33266d4af19a06ddcaed00ae263e7"),
    "ph_rooibos.glb": (POLYHAVEN % "wild_rooibos_bush", "0e37203893bbc028de96707a3b10e886cea17364bbc098e3001620f4a3c1faf0"),
    "ph_nettle.glb": (POLYHAVEN % "nettle_plant", "5eb92416036736d3b75fb2d940bd62d1ec2e28cd0dd43106092150320be73234"),
    "ph_deadtrunk.glb": (POLYHAVEN % "dead_tree_trunk", "3ba3a306fad3df9dd0f4094e58f7746e623a5460d6547cda937e5e19707452d7"),
    "ph_deadtrunk2.glb": (POLYHAVEN % "dead_tree_trunk_02", "07775391a04deb938ae355899901aefd518fee4d3b113f38ee69ad224c931497"),
    "ph_stump1.glb": (POLYHAVEN % "tree_stump_01", "bca44ab7a681c26af7e03eafb512fa6fa0ab4ba6eb64516b0d1aea4ae354bbf4"),
    "ph_stump2.glb": (POLYHAVEN % "tree_stump_02", "3c958518584ddb0efea3c329a94944bfa8e22a0cd5e10074257368ef9f88c727"),
    "ph_mossrocks1.glb": (POLYHAVEN % "rock_moss_set_01", "b99ac31b76b13c6520ad81ab7deac584b390678b9c2e05f79e6ba5541a7127e3"),
    "ph_mossrocks2.glb": (POLYHAVEN % "rock_moss_set_02", "2ce0f61cd4d7e3ed117198092c112c6f77f37d9fa528e456ab04d4d41dfbb650"),
    "ph_stone.glb": (POLYHAVEN % "stone_01", "19b9f8f6948fea021921864f49b4341c237f680d4bdba7011faf8856d8667b66"),
    "ph_boulder.glb": (POLYHAVEN % "boulder_01", "1b546cd988ddea371a35b8e07c083ccdee6295ffd890643d5f1e7003aed2a73d"),
    "ph_branches.glb": (POLYHAVEN % "dry_branches_medium_01", "7db1ba6efec25fcabf94fd724a9edb686342a410ba8609a7fc062234d59380c5"),
    "ph_gazania.glb": (POLYHAVEN % "flower_gazania", "a23c2713162f1e5659209268214d0dfadfdb3651fcf62269b17c2ad2dff60885"),
    "ph_weed.glb": (POLYHAVEN % "weed_plant_02", "489e3036f477f31c5301c1802b8c3df6e64763909a99c767ff425f8aefa5b79a"),
}


def read_glb(data):
    magic, version, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67:
        raise ValueError("not a glb")
    at = 12
    doc = None
    binary = b""
    while at < length:
        size, kind = struct.unpack_from("<II", data, at)
        chunk = data[at + 8:at + 8 + size]
        if kind == 0x4E4F534A:
            doc = json.loads(chunk)
        elif kind == 0x004E4942:
            binary = chunk
        at += 8 + size
    return doc, binary


def write_glb(doc, binary):
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    binary += b"\0" * (-len(binary) % 4)
    out = struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(text) + 8 + len(binary))
    out += struct.pack("<II", len(text), 0x4E4F534A) + text
    out += struct.pack("<II", len(binary), 0x004E4942) + binary
    return out


def view_bytes(doc, binary, index):
    view = doc["bufferViews"][index]
    start = view.get("byteOffset", 0)
    return binary[start:start + view["byteLength"]]


def repack(data, max_size):
    doc, binary = read_glb(data)
    # Drop the collision shapes from every list of children and from the scenes.
    dropped = {i for i, n in enumerate(doc.get("nodes", [])) if n.get("name", "").lower().endswith("_collider")}
    for n in doc.get("nodes", []):
        if "children" in n:
            n["children"] = [c for c in n["children"] if c not in dropped]
            if not n["children"]:
                del n["children"]
    for s in doc.get("scenes", []):
        s["nodes"] = [c for c in s.get("nodes", []) if c not in dropped]
    for i in dropped:
        doc["nodes"][i].pop("mesh", None)
        doc["nodes"][i].pop("children", None)
    # Pictures again, then every buffer view into a new binary chunk.
    images = {}
    for i, image in enumerate(doc.get("images", [])):
        if "bufferView" not in image:
            continue
        picture = Image.open(io.BytesIO(view_bytes(doc, binary, image["bufferView"])))
        picture.load()
        if max(picture.size) > max_size:
            scale = max_size / max(picture.size)
            picture = picture.resize((max(1, int(picture.width * scale)), max(1, int(picture.height * scale))), Image.LANCZOS)
        alpha = picture.mode in ("RGBA", "LA") or "transparency" in picture.info
        if alpha and picture.mode != "RGBA":
            picture = picture.convert("RGBA")
        if alpha and picture.getextrema()[3][0] == 255:
            alpha = False
        out = io.BytesIO()
        if alpha:
            picture.save(out, "PNG", optimize=True)
            image["mimeType"] = "image/png"
        else:
            picture.convert("RGB").save(out, "JPEG", quality=88, optimize=True)
            image["mimeType"] = "image/jpeg"
        images[image["bufferView"]] = out.getvalue()
    packed = b""
    for i, view in enumerate(doc.get("bufferViews", [])):
        part = images.get(i, view_bytes(doc, binary, i))
        packed += b"\0" * (-len(packed) % 8)
        view["byteOffset"] = len(packed)
        view["byteLength"] = len(part)
        packed += part
    doc["buffers"] = [{"byteLength": len(packed)}]
    return write_glb(doc, packed), len(dropped)


def fetch(url):
    # Poly Haven refuses the default User-Agent of urllib.
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "journey-assets/1.0"})) as r:
        return r.read()


def polyhaven_files(asset, cache):
    """The files of a Poly Haven model at 1k (glTF, binary, pictures, and the alpha picture if there is one): path -> bytes."""
    folder = os.path.join(cache, "polyhaven", asset) if cache else None
    if folder and os.path.exists(os.path.join(folder, "files.json")):
        names = json.load(open(os.path.join(folder, "files.json")))
        return {n: open(os.path.join(folder, n.replace("/", "_")), "rb").read() for n in names}
    listing = json.loads(fetch("https://api.polyhaven.com/files/%s" % asset))
    entry = listing["gltf"]["1k"]["gltf"]
    files = {"model.gltf": fetch(entry["url"])}
    for path, info in entry["include"].items():
        files[path] = fetch(info["url"])
    if "Alpha" in listing:
        alpha = listing["Alpha"]["1k"]
        info = alpha.get("png") or alpha.get("jpg")
        files["alpha"] = fetch(info["url"])
    if folder:
        os.makedirs(folder, exist_ok=True)
        for n, data in files.items():
            open(os.path.join(folder, n.replace("/", "_")), "wb").write(data)
        json.dump(sorted(files), open(os.path.join(folder, "files.json"), "w"))
    return files


def polyhaven_digest(files):
    h = hashlib.sha256()
    for name in sorted(files):
        h.update(name.encode() + b"\0" + files[name])
    return h.hexdigest()


def fit(picture, max_size):
    if max(picture.size) > max_size:
        scale = max_size / max(picture.size)
        picture = picture.resize((max(1, int(picture.width * scale)), max(1, int(picture.height * scale))), Image.LANCZOS)
    return picture


def polyhaven_glb(files, max_size):
    doc = json.loads(files["model.gltf"])
    binary = files[doc["buffers"][0]["uri"]]
    pictures = {}  # image index -> new bytes and type

    def picture(index):
        return Image.open(io.BytesIO(files[doc["images"][index]["uri"]])).convert("RGB")

    for material in doc.get("materials", []):
        pbr = material.get("pbrMetallicRoughness", {})
        base = pbr.get("baseColorTexture", {}).get("index")
        arm = pbr.pop("metallicRoughnessTexture", {}).get("index")
        occlusion = material.pop("occlusionTexture", {}).get("index", arm)
        if base is None:
            continue
        colour = picture(doc["textures"][base]["source"])
        if occlusion is not None:
            ao = picture(doc["textures"][occlusion]["source"]).split()[0].resize(colour.size)
            colour = ImageChops.multiply(colour, Image.merge("RGB", [ao, ao, ao]))
        cut = material.get("alphaMode") in ("MASK", "BLEND") and "alpha" in files
        colour = fit(colour, max_size)
        out = io.BytesIO()
        if cut:
            alpha = Image.open(io.BytesIO(files["alpha"])).convert("L").resize(colour.size)
            colour = colour.convert("RGBA")
            colour.putalpha(alpha)
            colour.save(out, "PNG", optimize=True)
            kind = "image/png"
        else:
            colour.save(out, "JPEG", quality=88, optimize=True)
            kind = "image/jpeg"
        pictures[doc["textures"][base]["source"]] = (out.getvalue(), kind)
        normal = material.get("normalTexture", {}).get("index")
        if normal is not None:
            source = doc["textures"][normal]["source"]
            if source not in pictures:
                out = io.BytesIO()
                fit(picture(source), max_size).save(out, "JPEG", quality=92, optimize=True)
                pictures[source] = (out.getvalue(), "image/jpeg")
    # Only what is still used: the attributes without tangents, the pictures above.
    for mesh in doc.get("meshes", []):
        for prim in mesh["primitives"]:
            for name in list(prim["attributes"]):
                if name not in ("POSITION", "NORMAL", "TEXCOORD_0", "COLOR_0", "JOINTS_0", "WEIGHTS_0"):
                    del prim["attributes"][name]
    used_textures = sorted({t["index"] for m in doc.get("materials", []) for t in [m.get("normalTexture"), m.get("pbrMetallicRoughness", {}).get("baseColorTexture")] if t})
    texture_map = {old: new for new, old in enumerate(used_textures)}
    used_images = sorted({doc["textures"][t]["source"] for t in used_textures})
    image_map = {old: new for new, old in enumerate(used_images)}
    for m in doc.get("materials", []):
        for t in [m.get("normalTexture"), m.get("pbrMetallicRoughness", {}).get("baseColorTexture")]:
            if t:
                t["index"] = texture_map[t["index"]]
    doc["textures"] = [dict(doc["textures"][t], source=image_map[doc["textures"][t]["source"]]) for t in used_textures]
    used_accessors = sorted({a for mesh in doc.get("meshes", []) for p in mesh["primitives"] for a in list(p["attributes"].values()) + ([p["indices"]] if "indices" in p else [])})
    accessor_map = {old: new for new, old in enumerate(used_accessors)}
    for mesh in doc.get("meshes", []):
        for p in mesh["primitives"]:
            p["attributes"] = {k: accessor_map[v] for k, v in p["attributes"].items()}
            if "indices" in p:
                p["indices"] = accessor_map[p["indices"]]
    accessors = [doc["accessors"][a] for a in used_accessors]
    views = []
    packed = b""
    view_map = {}
    for a in accessors:
        old = a["bufferView"]
        if old not in view_map:
            v = dict(doc["bufferViews"][old])
            part = binary[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]]
            packed += b"\0" * (-len(packed) % 8)
            v["byteOffset"] = len(packed)
            v["buffer"] = 0
            packed += part
            view_map[old] = len(views)
            views.append(v)
        a["bufferView"] = view_map[old]
    images = []
    for old in used_images:
        data, kind = pictures[old]
        packed += b"\0" * (-len(packed) % 8)
        views.append({"buffer": 0, "byteOffset": len(packed), "byteLength": len(data)})
        packed += data
        images.append({"bufferView": len(views) - 1, "mimeType": kind})
    doc["accessors"] = accessors
    doc["bufferViews"] = views
    doc["images"] = images
    doc["buffers"] = [{"byteLength": len(packed)}]
    doc.pop("samplers", None) if not any("sampler" in t for t in doc["textures"]) else None
    return write_glb(doc, packed)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--cache", help="folder of downloads (read first, written after downloading)")
    parser.add_argument("--only", help="only these files, separated by commas (such as fern.glb)")
    parser.add_argument("--max-size", type=int, default=512, help="largest side of a picture (default %(default)s)")
    args = parser.parse_args()
    target = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets", "journey")
    os.makedirs(target, exist_ok=True)
    only = set(args.only.split(",")) if args.only else None
    for name, (url, sha) in SOURCES.items():
        if only and name not in only:
            continue
        if url.startswith("polyhaven:"):
            files = polyhaven_files(url.split(":", 1)[1], args.cache)
            digest = polyhaven_digest(files)
            if sha and digest != sha:
                sys.exit("%s: SHA-256 %s, expected %s" % (name, digest, sha))
            out = polyhaven_glb(files, args.max_size)
            open(os.path.join(target, name), "wb").write(out)
            print("%-18s %8d -> %8d bytes, sha256 %s" % (name, sum(len(d) for d in files.values()), len(out), digest))
            continue
        cached = os.path.join(args.cache, name) if args.cache else None
        if cached and os.path.exists(cached):
            data = open(cached, "rb").read()
        else:
            with urllib.request.urlopen(url) as r:
                data = r.read()
            if cached:
                os.makedirs(args.cache, exist_ok=True)
                open(cached, "wb").write(data)
        digest = hashlib.sha256(data).hexdigest()
        if sha and digest != sha:
            sys.exit("%s: SHA-256 %s, expected %s" % (name, digest, sha))
        out, dropped = repack(data, args.max_size)
        open(os.path.join(target, name), "wb").write(out)
        print("%-18s %8d -> %8d bytes, %d collider%s dropped, sha256 %s" % (name, len(data), len(out), dropped, "" if dropped == 1 else "s", digest))


if __name__ == "__main__":
    main()

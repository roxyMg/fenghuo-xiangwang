"""Register supplied scenery without resampling or changing a single PNG pixel.

Uses only Python's standard library. PNG alpha is inspected to record atlas crops;
production PNGs are byte-for-byte copies and original files remain untouched.
"""

from pathlib import Path
import hashlib
import json
import re
import shutil
import struct
import zlib


ROOT = Path(__file__).resolve().parents[1]
SCENERY = "assets/art/scenery/yongchang_scenery_02"
FIELDS = "assets/art/terrain/yongchang_fields_01"
SOURCES = {
    "tree": ("树1.png", f"{SCENERY}/broadleaf_tree.png"),
    "forest": ("树林.png", f"{SCENERY}/forest_clusters.png"),
    "hay": ("金色草垛素材.png", f"{SCENERY}/golden_haystack.png"),
    "salt": ("粗盐堆与卷边草席.png", f"{SCENERY}/salt_stack_mat.png"),
    "wood": ("竹篮与捆扎木柴插画.png", f"{SCENERY}/basket_firewood.png"),
    "drying": ("木架晾谷与三束金色稻穗.png", f"{SCENERY}/grain_drying_rack.png"),
    "rice": ("四格金穗水稻田ಾಳಿ.png", f"{FIELDS}/golden_rice_plots.png"),
    "salt_field": ("四格盐田水彩插画.png", f"{FIELDS}/salt_pan_plots.png"),
    "boats": ("四向木船.png", f"{SCENERY}/wooden_boats_four_directions.png"),
    "docks": ("木质码头素材图集.png", f"{SCENERY}/wooden_dock_parts.png"),
}
# Regions were inspected in the supplied sheets. A tight alpha crop stays inside
# each selected pose/prop; no sampled neighbour is included in the atlas frame.
FRAMES = {
    "tree": ("tree", None),
    "forest_patch": ("forest", (580, 818, 270, 132)),
    "haystack": ("hay", None),
    "salt_stack": ("salt", None),
    "basket_firewood": ("wood", None),
    "grain_drying_rack": ("drying", None),
    "rice_plots": ("rice", None),
    "salt_pan_plots": ("salt_field", None),
    "boat_down": ("boats", (0, 130, 285, 650)),
    "boat_up": ("boats", (300, 130, 260, 650)),
    "boat_left": ("boats", (560, 320, 590, 250)),
    "boat_right": ("boats", (1170, 320, 604, 250)),
    "dock_long_horizontal": ("docks", (0, 80, 760, 235)),
    "dock_long_vertical": ("docks", (775, 0, 220, 650)),
    "dock_short_horizontal": ("docks", (1040, 95, 360, 220)),
    "dock_corner_left": ("docks", (135, 345, 270, 290)),
    "dock_corner_right": ("docks", (440, 345, 260, 290)),
    "dock_tee": ("docks", (1020, 355, 360, 280)),
    "dock_cross": ("docks", (1390, 300, 370, 335)),
}


def png_alpha(path: Path) -> tuple[int, int, bytes]:
    """Decode only the independent alpha channel of an 8-bit RGBA PNG."""
    raw = path.read_bytes()
    if raw[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Not a PNG: {path}")
    width, height, depth, color, _, _, interlace = struct.unpack(
        ">IIBBBBB", raw[16:29])
    if (depth, color, interlace) != (8, 6, 0):
        raise ValueError(f"Expected non-interlaced RGBA8 source: {path}")
    blocks = []
    offset = 8
    while offset < len(raw):
        size = struct.unpack(">I", raw[offset:offset + 4])[0]
        if raw[offset + 4:offset + 8] == b"IDAT":
            blocks.append(raw[offset + 8:offset + 8 + size])
        offset += size + 12
    pixels = zlib.decompress(b"".join(blocks))
    stride = width * 4 + 1
    alpha = bytearray(width * height)
    previous = bytearray(width)
    for y in range(height):
        row = pixels[y * stride:(y + 1) * stride]
        mode = row[0]
        current = bytearray(row[4::4])
        for x in range(width):
            left = current[x - 1] if x else 0
            up = previous[x]
            diagonal = previous[x - 1] if x else 0
            if mode == 1:
                predictor = left
            elif mode == 2:
                predictor = up
            elif mode == 3:
                predictor = (left + up) // 2
            elif mode == 4:
                estimate = left + up - diagonal
                distances = (abs(estimate - left), abs(estimate - up),
                             abs(estimate - diagonal))
                predictor = (left, up, diagonal)[distances.index(min(distances))]
            elif mode == 0:
                predictor = 0
            else:
                raise ValueError(f"Unsupported PNG filter {mode}: {path}")
            current[x] = (current[x] + predictor) & 255
        alpha[y * width:(y + 1) * width] = current
        previous = current
    return width, height, bytes(alpha)


def alpha_crop(image: tuple[int, int, bytes], region: tuple | None) -> list[int]:
    width, height, alpha = image
    x, y, w, h = region or (0, 0, width, height)
    if x < 0 or y < 0 or x + w > width or y + h > height:
        raise ValueError(f"Crop outside image: {region}, {width}x{height}")
    first_x, first_y, last_x, last_y = width, height, -1, -1
    for row in range(y, y + h):
        for column in range(x, x + w):
            if alpha[row * width + column] > 25:
                first_x = min(first_x, column)
                last_x = max(last_x, column)
                first_y = min(first_y, row)
                last_y = max(last_y, row)
    if last_x < first_x:
        raise ValueError(f"Empty frame: {region}")
    # Retain a two-pixel transparent gutter for filtered atlas sampling.
    first_x, first_y = max(x, first_x - 2), max(y, first_y - 2)
    last_x, last_y = min(x + w - 1, last_x + 2), min(y + h - 1, last_y + 2)
    return [first_x, first_y, last_x - first_x + 1, last_y - first_y + 1]


def prepare_import(target: str) -> None:
    path = ROOT / (target + ".import")
    if path.exists():
        text = path.read_text(encoding="utf-8")
    else:
        template = ROOT / "assets/art/scenery/yongchang_docks_01/dock_long_horizontal.png.import"
        text = template.read_text(encoding="utf-8")
        old_source = re.search(r'^source_file="([^"]+)"', text, re.M)[1]
        old_cache = re.search(r'^path="([^"]+)"', text, re.M)[1]
        source = "res://" + target
        cache = "res://.godot/imported/" + Path(target).name + "-" + hashlib.md5(
            source.encode("utf-8")).hexdigest() + ".ctex"
        text = re.sub(r'^uid=.*\n', "", text, flags=re.M)
        text = text.replace(old_source, source).replace(old_cache, cache)
    text = text.replace("mipmaps/generate=false", "mipmaps/generate=true")
    path.write_text(text, encoding="utf-8", newline="\n")


def main() -> None:
    manifest = {
        "date": "2026-12-06", "provider": "User supplied; author/tool unconfirmed",
        "preparation": "Original pixels retained; byte-identical PNG copies and atlas crops only",
        "sources": {}, "frames": {},
    }
    images = {}
    for key, (filename, target) in SOURCES.items():
        source = ROOT / "art" / "景致" / filename
        destination = ROOT / target
        images[key] = png_alpha(source)
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        destination.parent.mkdir(parents=True, exist_ok=True)
        if not destination.exists() or hashlib.sha256(destination.read_bytes()).hexdigest() != digest:
            shutil.copyfile(source, destination)
        prepare_import(target)
        manifest["sources"][key] = {
            "source": source.relative_to(ROOT).as_posix(),
            "production": target, "sha256": digest,
            "canvas_size": list(images[key][:2]),
        }
    for name, (key, region) in FRAMES.items():
        manifest["frames"][name] = {
            "texture": "res://" + SOURCES[key][1],
            "region": alpha_crop(images[key], region),
        }
    path = ROOT / SCENERY / "source_manifest.json"
    path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Scenery preparation: {len(SOURCES)} unchanged source copies, {len(FRAMES)} atlas frames")


if __name__ == "__main__":
    main()

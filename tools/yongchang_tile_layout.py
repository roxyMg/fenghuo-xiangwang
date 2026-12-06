"""Bake the playable map to one authoritative 32-unit ground tile per cell.

Authored areas remain useful editing inputs. They are rasterised here, once,
instead of being drawn over each other at runtime. Structures are a separate
occupancy layer and never replace the ground's terrain identity.
"""

import math

SIZE = 32


def _inside(p, poly):
    x, y = p
    inside = False
    for a, b in zip(poly, poly[1:] + poly[:1]):
        if (a[1] > y) != (b[1] > y):
            if x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0]:
                inside = not inside
    return inside


def _segment_hits(a, b, r):
    dx, dy = b[0] - a[0], b[1] - a[1]
    lo, hi = 0.0, 1.0
    for p, q in [(-dx, a[0] - r[0]), (dx, r[0] + r[2] - a[0]),
                 (-dy, a[1] - r[1]), (dy, r[1] + r[3] - a[1])]:
        if p == 0:
            if q < 0:
                return False
        elif p < 0:
            lo = max(lo, q / p)
        else:
            hi = min(hi, q / p)
        if lo > hi:
            return False
    return True


def _touches(poly, cx, cy):
    # An inset excludes mere shared boundaries, including negative coordinates.
    r = [cx * SIZE + 0.001, cy * SIZE + 0.001, SIZE - 0.002, SIZE - 0.002]
    corners = [[r[0], r[1]], [r[0] + r[2], r[1]],
               [r[0] + r[2], r[1] + r[3]], [r[0], r[1] + r[3]]]
    return (any(_inside(p, poly) for p in corners)
            or any(r[0] <= p[0] <= r[0] + r[2] and r[1] <= p[1] <= r[1] + r[3] for p in poly)
            or any(_segment_hits(a, b, r) for a, b in zip(poly, poly[1:] + poly[:1])))


def _rect_cells(r):
    x, y, w, h = r
    return ((cx, cy) for cy in range(math.floor(y / SIZE), math.ceil((y + h) / SIZE))
            for cx in range(math.floor(x / SIZE), math.ceil((x + w) / SIZE)))


def _merge_cells(cells):
    """Merge equal horizontal runs vertically; collision has no per-cell seams."""
    rows = {}
    for x, y in cells:
        rows.setdefault(y, []).append(x)
    finished, active = [], {}
    for y in sorted(rows):
        xs = sorted(rows[y])
        runs = []
        for x in xs:
            if runs and runs[-1][1] == x:
                runs[-1][1] = x + 1
            else:
                runs.append([x, x + 1])
        next_active = {}
        for lo, hi in runs:
            key = (lo, hi)
            rect = active.pop(key, None)
            if rect is not None and rect[1] + rect[3] == y * SIZE:
                rect[3] += SIZE
            else:
                if rect is not None:
                    finished.append(rect)
                rect = [lo * SIZE, y * SIZE, (hi - lo) * SIZE, SIZE]
            next_active[key] = rect
        finished.extend(active.values())
        active = next_active
    finished.extend(active.values())
    return finished


def bake_ground(data):
    data["terrain_kinds"] = [kind for kind in data["terrain_kinds"] if kind != "reserved"]
    x, y, w, h = data["bounds"]
    ground = {(cx, cy): ("plain", "")
              for cy in range(y // SIZE, (y + h) // SIZE)
              for cx in range(x // SIZE, (x + w) // SIZE)}
    obstacles = {}
    for surface in data["surfaces"]:
        kind = surface["kind"]
        if kind == "plain":
            continue
        style = surface.get("style", "")
        if surface["name"].startswith("NorthRicePaddy"):
            style = "rice_paddy"
        points = surface["points"]
        xs, ys = zip(*points)
        bounds = [min(xs), min(ys), max(xs) - min(xs), max(ys) - min(ys)]
        for cell in _rect_cells(bounds):
            if cell not in ground:
                continue
            if kind in ("water", "ridge"):
                if _touches(points, *cell):
                    obstacles[cell] = (kind, style)
            elif _inside([cell[0] * SIZE + 16, cell[1] * SIZE + 16], points):
                ground[cell] = (kind, style)
    ground.update(obstacles)
    for road in data["roads"]:
        for a, b in zip(road["points"], road["points"][1:]):
            pad = road["width"] / 2
            rect = [min(a[0], b[0]) - pad, min(a[1], b[1]) - pad,
                    abs(a[0] - b[0]) + pad * 2, abs(a[1] - b[1]) + pad * 2]
            for cell in _rect_cells(rect):
                if cell in ground and ground[cell][0] not in ("water", "ridge", "wetland"):
                    ground[cell] = ("road", "")
    for bridge in data["bridges"]:
        for cell in _rect_cells(bridge["rect"]):
            if cell in ground and ground[cell][0] != "ridge":
                ground[cell] = ("bridge", "")

    refuge = data.get("refuge_core", {})
    parts = data["walls"] + data["towers"] + data["structures"]
    parts += refuge.get("structures", []) + refuge.get("walls", [])
    solid = {cell for part in parts for cell in _rect_cells(part["rect"])}
    solid.update(cell for prop in data.get("props", [])
                 if prop.get("blocking", prop["kind"] == "tree")
                 for cell in _rect_cells(prop["rect"]))
    occupied = set(solid)
    if refuge:
        occupied.update(_rect_cells(refuge["bounds"]))

    types = sorted(set(ground.values()))
    indexes = {value: i for i, value in enumerate(types)}
    data["ground_types"] = [dict(kind=kind, style=style) for kind, style in types]
    data["ground_tiles"] = [value for cell, kind in ground.items() for value in (*cell, indexes[kind])]
    data["ground_collisions"] = _merge_cells({cell for cell, kind in ground.items()
                                             if kind[0] in ("water", "ridge")})
    data["blocked_cells"] = [value for cell in sorted(occupied & ground.keys()) for value in cell]
    data["cells"] = [value for cell, kind in ground.items()
                     for value in (*cell, data["terrain_kinds"].index(kind[0]))]
    data.pop("reserved_rects", None)
    return ground_atlas(data["ground_types"])


def ground_atlas(types):
    palette = {"plain": "b5b9b1", "field": "a1a99b", "slope": "929b90",
               "ridge": "646f69", "wetland": "9aa9a5", "water": "768f98",
               "road": "cac7b7", "bridge": "dad8c9", "rice_paddy": "b8ae7c",
               "salt_pan": "c5c1a6", "dry_ground": "b5b9b1", "estuary": "7f9da5", "shore": "b5b39b"}
    pieces = []
    for i, item in enumerate(types):
        kind, style = item["kind"], item["style"]
        color = palette.get(style, palette[kind])
        detail = ""
        if kind == "field" and style != "dry_ground":
            detail = '<path d="M0 8H32M0 24H32" stroke="#798675" stroke-opacity=".35"/>'
        elif kind == "bridge":
            detail = '<path d="M0 8H32M0 16H32M0 24H32" stroke="#9a9e90" stroke-width="1"/>'
        pieces.append(f'<g transform="translate({i * SIZE},0)"><path fill="#{color}" d="M0 0h32v32H0z"/>{detail}</g>')
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{len(types) * SIZE}" height="32">{"".join(pieces)}</svg>'

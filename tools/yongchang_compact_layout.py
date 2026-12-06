"""Gameplay-scale Yongchang layout, authored independently of the reference map.

Coordinates are engine units (32 per grid cell), not historical metres. The
shared generator adds the conservative terrain mask and writes the JSON.
"""


def merge_road_segments(roads):
    """Keep one centreline per shared interval, using the widest authored road.

    Routes stay independent: this merges only the static road surface. Splitting
    at width changes preserves the union of the original square-ended footprints.
    """
    groups = {}
    for road in roads:
        for first, second in zip(road["points"], road["points"][1:]):
            if first == second:
                continue
            horizontal = first[1] == second[1]
            if not horizontal and first[0] != second[0]:
                raise ValueError("Compact roads must use orthogonal segments: " + road["name"])
            axis = 0 if horizontal else 1
            fixed = first[1 - axis]
            start, end = sorted((first[axis], second[axis]))
            groups.setdefault((axis, fixed), []).append((start, end, road))

    result, name_counts = [], {}
    for (axis, fixed), segments in groups.items():
        cuts = sorted({value for start, end, _ in segments for value in (start, end)})
        spans = []
        for start, end in zip(cuts, cuts[1:]):
            middle = (start + end) / 2
            active = [road for lo, hi, road in segments if lo <= middle <= hi]
            if not active:
                continue
            owner = max(active, key=lambda road: road["width"])
            sources = {road["name"] for road in active}
            if spans and spans[-1][1] == start and spans[-1][2]["width"] == owner["width"]:
                spans[-1][1] = end
                spans[-1][3].update(sources)
            else:
                spans.append([start, end, owner, sources])
        for start, end, owner, sources in spans:
            count = name_counts.get(owner["name"], 0)
            name_counts[owner["name"]] = count + 1
            name = owner["name"] + (f"_{count:02}" if count else "")
            vertices = [[start, fixed], [end, fixed]] if axis == 0 else [[fixed, start], [fixed, end]]
            result.append(dict(name=name, points=vertices, width=owner["width"],
                               basis=owner["basis"], sources=sorted(sources)))
    return result


def build_layout():
    width, height, east_y = 768, 1280, 640
    bounds = [-768, -640, 3840, 2688]
    data = {
        "version": "0.6",
        "layout_kind": "compact",
        "pixels_per_metre": 0.0,
        "cell_size": 32,
        "bounds": bounds,
        "fortress": [0, 0, width, height],
        "barbican": [768, 480, 256, 320],
        "views": [[-704, -608, 3712, 2624], [640, -512, 1024, 1920],
                  [-256, -608, 1152, 960], [192, 1184, 1408, 832], [0, 32, 320, 480],
                  [1376, -608, 1632, 2176], [1376, 1408, 1632, 608],
                  [1440, -608, 1568, 992]],
        "inference_lines": [[[-432, -576], [-400, 1984]],
                            [[3008, -576], [3008, 1984]]],
        "surfaces": [], "roads": [], "bridges": [], "walls": [],
        "towers": [], "platforms": [], "markers": [], "routes": [],
        "villages": [], "structures": [], "props": [],
        "zones": [],
        "graph": {"nodes": {}, "edges": []},
    }

    def points(rect):
        x, y, w, h = rect
        return [[x, y], [x + w, y], [x + w, y + h], [x, y + h]]

    def surface(name, kind, polygon, basis="inferred", style=None):
        item = dict(name=name, kind=kind, points=polygon, basis=basis)
        if style is not None:
            item["style"] = style
        data["surfaces"].append(item)

    def rectangle(name, kind, rect, basis="design", style=None):
        surface(name, kind, points(rect), basis, style)

    def road(name, vertices, road_width=64):
        data["roads"].append(dict(name=name, points=vertices, width=road_width, basis="design"))

    def bridge(name, rect):
        data["bridges"].append(dict(name=name, rect=rect, basis="design"))

    def wall(name, rect):
        data["walls"].append(dict(name=name, rect=rect, basis="design", height_m=5.6))

    def marker(name, label, point, kind="landmark", detail="", priority=1, basis="design"):
        data["markers"].append(dict(name=name, label=label, point=point, kind=kind,
                                    detail=detail, priority=priority, basis=basis))

    def route(name, label, vertices, kind, nights):
        data["routes"].append(dict(name=name, label=label, points=vertices, kind=kind,
                                   nights=nights, basis="design"))

    rectangle("AlluvialPlain", "plain", bounds)
    surface("WesternFoothills", "slope", [[-768, -640], [-448, -640], [-400, -96],
            [-464, 224], [-416, 560], [-448, 896], [-400, 1248], [-432, 2048], [-768, 2048]])
    surface("WesternRidge", "ridge", [[-768, -640], [-608, -640], [-560, -64],
            [-608, 256], [-560, 576], [-592, 896], [-544, 1248], [-592, 2048], [-768, 2048]])
    # The old blanket of eastern wet ground becomes a southern fringe. The
    # centre stays dry enough for connected forward defenses and retreat lanes.
    surface("EasternWetGround", "wetland", [[1568, 1664], [1888, 1664],
            [2112, 1552], [2464, 1600], [2768, 1536], [3072, 1504],
            [3072, 2048], [1568, 2048]], "design", "shore")
    for index, rect in enumerate([
        [-256, 64, 128, 192], [-256, 432, 128, 128], [-256, 736, 128, 128],
        [-256, 1088, 128, 192], [1184, -64, 224, 192], [1184, 384, 224, 192],
        [1184, 1088, 224, 96], [1184, 1312, 224, 96], [1568, 384, 128, 256],
    ]):
        rectangle(f"OuterField_{index:02}", "field", rect, "inferred")
    for index, rect in enumerate([
        [64, 64, 96, 160], [64, 416, 96, 128], [64, 768, 96, 96],
        [64, 1056, 96, 128], [304, 96, 128, 224], [304, 768, 128, 224],
        [608, 96, 96, 224], [608, 896, 96, 256],
    ]):
        if index != 0:
            rectangle(f"InnerField_{index:02}", "field", rect)

    # Drainage-fed agricultural blocks surround clear main and lateral roads.
    # This is authored countryside, not an assertion about the historical coast.
    for index, rect in enumerate([
        [1600, 320, 224, 416], [1968, 448, 176, 288], [2256, 448, 144, 288],
        [2512, 448, 128, 256], [2752, 448, 128, 288],
        [1600, 1024, 224, 128], [1968, 992, 176, 160], [2256, 992, 144, 160],
        [2512, 1056, 128, 160], [2752, 1024, 128, 128],
        [1600, 1328, 224, 112], [1968, 1392, 176, 128], [2256, 1392, 144, 128],
    ], 1):
        rectangle(f"FrontierRiceField_{index:02}", "field", rect, style="rice_paddy")
    for name, rect in [
        ("FrontierInnerDryGround", [1696, 864, 128, 64]),
        ("FrontierMiddleDryGround", [1952, 864, 192, 64]),
        ("FrontierOuterDryGround", [2512, 736, 128, 64]),
        ("EstuaryLandingGround", [1584, 1632, 240, 224]),
    ]:
        rectangle(name, "field", rect, style="dry_ground")

    # Keep water widths and bridge clearances independent of city compression.
    for name, rect in [
        ("MoatWest", [-80, -80, 32, 1440]),
        ("MoatNorth", [-80, -80, 944, 32]),
        ("MoatSouth", [-80, 1328, 944, 32]),
        ("MoatEastNorth", [832, -80, 32, 480]),
        ("MoatEastSouth", [832, 880, 32, 480]),
        ("BarbicanMoatNorth", [832, 400, 288, 32]),
        ("BarbicanMoatEast", [1088, 400, 32, 480]),
        ("BarbicanMoatSouth", [832, 848, 288, 32]),
        ("UpperCanal", [208, -80, 32, 1440]),
        ("LowerCanal", [528, -80, 24, 1440]),
        ("EastDrain", [1488, -640, 32, 2496]),
        ("WestCollector", [-352, -640, 32, 2496]),
        ("SouthCollector", [-352, 1568, 1872, 32]),
        ("NorthPaddyIrrigation", [64, -576, 16, 352]),
        ("SouthFishingReach", [1056, 1568, 32, 352]),
        ("SouthFishingBend", [1056, 1888, 352, 32]),
    ]:
        rectangle(name, "water", rect)
    for name, rect in [
        ("FrontierCanalWest", [1888, 160, 32, 1280]),
        ("FrontierCanalEast", [2448, 160, 32, 1280]),
        # Feed both field canals from the upstream reach of the existing drain.
        # Overlapping junctions keep visible water and the terrain mask connected.
        ("FrontierSupplyCanal", [1504, 144, 976, 32]),
        ("FrontierWestTail", [1888, 1424, 32, 176]),
        ("FrontierEastTail", [2448, 1424, 32, 176]),
        # Return field drainage through the southern collector to the existing
        # drain's outfall, rather than drawing tidal water from the estuary.
        ("FrontierReturnCollector", [1504, 1568, 976, 32]),
        ("FrontierIrrigationNorthWest", [1920, 544, 224, 16]),
        ("FrontierIrrigationNorthEast", [2272, 544, 176, 16]),
        ("FrontierIrrigationSouthWest", [1920, 1056, 224, 16]),
        ("FrontierIrrigationSouthEast", [2272, 1056, 176, 16]),
        # The existing southern fishing bend and eastern drain meet the estuary
        # below every established evacuation/assault corridor.
        ("EstuaryFishingConnector", [1408, 1888, 112, 32]),
        ("EstuaryDrainConnector", [1488, 1824, 32, 96]),
    ]:
        rectangle(name, "water", rect, style="estuary" if name.startswith("Estuary") else None)
    surface("EstuaryHead", "water", [[1520, 1888], [1840, 1872],
            [1840, 2048], [1664, 1984], [1520, 1920]], "design", "estuary")
    surface("EstuaryWater", "water", [[1840, 1872], [2048, 1792], [2240, 1728],
            [2432, 1696], [2656, 1664], [3072, 1568], [3072, 2048], [1840, 2048]],
            "design", "estuary")
    for index, (x, y) in enumerate(((x, y) for y in [-544, -352]
                                   for x in [1664, 1984, 2304, 2624]), 1):
        rectangle(f"NorthernSaltPan_{index:02}", "water", [x, y, 224, 128],
                  style="salt_pan")
    for index, y in enumerate([160, 416, 768, 1024, 1152]):
        if y != 160:
            # A complete water tile must leave the north cross-street at y448
            # clear; the refuge footbridge spans this upstream irrigation reach.
            rectangle(f"UpperBranch_{index}", "water", [104, 384 if y == 416 else y, 104, 8])
        rectangle(f"LowerBranch_{index}", "water", [552, y, 72, 8])

    # All five formal eastern approaches retain their old points. Each new
    # prefix adds 1,280 units: 32 cells eastward plus two four-cell turns.
    frontier_prefixes = {
        "East": [[2944, 960], [2688, 960], [2688, 832], [2208, 832],
                 [2208, 960], [1920, 960]],
        "North": [[2944, 256], [2688, 256], [2688, 384], [2208, 384],
                  [2208, 256], [1920, 256]],
        "South": [[2944, 1216], [2688, 1216], [2688, 1344], [2208, 1344],
                  [2208, 1216], [1920, 1216]],
    }
    road("EastCauseway", frontier_prefixes["East"] + [[1248, 960], [896, 960],
         [896, 800], [896, east_y], [640, east_y]])
    road("OuterEastLoop", [[1248, -192], [1248, 1472]])
    road("NorthApproach", [[-448, -192], [1248, -192]])
    road("SouthApproach", [[-448, 1472], [1248, 1472]])
    road("NorthGateStreet", [[384, -192], [384, 1472]])
    road("WestApproach", [[-448, east_y], [640, east_y]])
    road("WestFieldLane", [[-144, -192], [-144, 1472]], 40)
    # The northern road stops at the field-side lateral: no road/bridge to the fort.
    road("NorthEastLane", frontier_prefixes["North"] + [[1664, 256]])
    road("SouthEastLane", frontier_prefixes["South"] + [[1248, 1216]])
    frontier_laterals = [
        [[1664, 256], [1664, 960], [1664, 1216], [1664, 1472]],
        [[2208, 256], [2208, 384], [2208, 832], [2208, 960],
         [2208, 1216], [2208, 1344], [2208, 1472]],
        [[2688, 256], [2688, 384], [2688, 832], [2688, 960],
         [2688, 1216], [2688, 1344], [2688, 1536]],
        [[1664, 1472], [1664, 1760], [1744, 1760], [1744, 1824]],
    ]
    for index, path in enumerate(frontier_laterals, 1):
        road(f"FrontierLateral_{index:02}", path, 48)
    road("UpperCanalStreet", [[272, 64], [272, 1216]], 32)
    road("LowerCanalStreet", [[496, 64], [496, 1216]], 32)
    road("RefugeApproach", [[112, 640], [112, 272]], 40)
    road("WestRefugeApproach", [[96, 960], [80, 960], [80, 640], [112, 640]], 32)
    bridge("RefugeBranchBridge", [80, 400, 64, 48])
    for name, y in [("InnerNorthCross", 448), ("InnerCrossStreet", 640), ("InnerSouthCross", 1088)]:
        road(name, [[48, y], [720, y]], 64 if y == 640 else 48)
        bridge("Upper" + name + "Bridge", [192, y - 32, 64, 64])
        bridge("Lower" + name + "Bridge", [512, y - 32, 56, 64])
    for y in [352, 960]:
        road(f"SmallGateLane_{y}", [[-144, y], [96, y]], 32)
        bridge(f"SmallGateBridge_{y}", [-96, y - 24, 64, 48])
    for name, rect in [
        ("EastOuterBridge", [864, 832, 64, 64]),
        ("NorthGateBridge", [352, -96, 64, 64]),
        ("SouthGateBridge", [352, 1312, 64, 64]),
        ("WestGateBridge", [-96, 608, 64, 64]),
        ("EastDrainMainBridge", [1472, 928, 64, 64]),
        ("EastDrainSouthBridge", [1472, 1184, 64, 64]),
        ("WestCollectorBridge", [-368, 608, 64, 64]),
        ("WestCollectorNorthBridge", [-368, -224, 64, 64]),
        ("WestCollectorSouthBridge", [-368, 1440, 64, 64]),
    ]:
        bridge(name, rect)
    for name, rect in [
        ("FrontierWestNorth", [1856, 224, 96, 64]),
        ("FrontierWestMain", [1856, 928, 96, 64]),
        ("FrontierWestSouth", [1856, 1184, 96, 64]),
        ("FrontierEastNorth", [2416, 352, 96, 64]),
        ("FrontierEastMain", [2416, 800, 96, 64]),
        ("FrontierEastSouth", [2416, 1312, 96, 64]),
        ("FrontierCollectorLandingBridge", [1632, 1552, 64, 64]),
    ]:
        bridge(name, rect)

    # Original walls remain four continuous barriers, saved as short modules.
    def wall_run(name, fixed, limit, gaps, vertical=False):
        start = 0
        for gap_start, gap_end in sorted(gaps) + [(limit, limit)]:
            while start < gap_start:
                length = min(128, gap_start - start)
                rect = [fixed - 8, start, 16, length] if vertical else [start, fixed - 8, length, 16]
                wall(f"{name}_{start:04}", rect)
                start += length
            start = gap_end

    water_gaps = [(200, 248), (352, 416), (520, 560)]
    wall_run("NorthWall", 0, width, water_gaps)
    wall_run("SouthWall", height, width, water_gaps)
    wall_run("WestWall", 0, height, [(336, 368), (608, 672), (944, 976)], True)
    wall_run("EastWall", width, height, [(608, 672)], True)
    for i in range(2):
        wall(f"BarbicanNorth_{i}", [768 + i * 128, 472, 128, 16])
    for i in range(3):
        wall(f"BarbicanEast_{i}", [1016, 480 + i * 112, 16, min(112, 320 - i * 112)])
    wall("BarbicanSouthWest", [768, 792, 96, 16])
    wall("BarbicanSouthEast", [928, 792, 96, 16])

    for side in ["North", "South"]:
        for index, x in enumerate([96, 448, 672], 1):
            data["towers"].append(dict(name=f"Bastion_{side}_{index:02}",
                rect=[x - 24, -40 if side == "North" else 1272, 48, 48], basis="design"))
    for index, y in enumerate([160, 1120], 1):
        data["towers"].append(dict(name=f"Bastion_West_{index:02}",
            rect=[-40, y - 24, 48, 48], basis="design"))
    platform_specs = [
        ("EastNorth", [760, 224, 64, 64], [792, 256], [0, 1], "东墙北台"),
        ("EastSouth", [760, 992, 64, 64], [792, 1024], [0, -1], "东墙南台"),
        ("BarbicanNorth", [1016, 528, 64, 64], [1024, 560], [-0.70710678, 0.70710678], "瓮城北侧射台"),
        ("BarbicanSouth", [1016, 688, 64, 64], [1024, 720], [-0.70710678, -0.70710678], "瓮城南侧射台"),
    ]
    for name, rect, position, facing, label in platform_specs:
        tower_name = "Bastion_" + name
        data["towers"].append(dict(name=tower_name, rect=rect, basis="design"))
        data["platforms"].append(dict(name=name, tower_name=tower_name, rect=rect,
            position=position, facing=facing, range=160, half_angle_degrees=60,
            label=label, basis="design"))

    # Fictional single-core compound, fitted between the west wall and Upper
    # Canal. The open forecourt and flag base stay walkable for arrival paths.
    data["refuge_core"] = dict(name="RefugeCore", label="宗祠避难院",
        bounds=[32, 64, 160, 256], flag=[144, 272], entrance=[112, 320],
        arrival=[112, 272], safe_area=[80, 160, 64, 80], capacity=12,
        network_role="source", max_health=100, destruction_result="core_destroyed", basis="design",
        structures=[
            dict(name="AncestralHall", rect=[48, 80, 128, 64], kind="hall", facing=[0, 1], basis="design"),
            dict(name="WestShelterWing", rect=[48, 160, 24, 64], kind="house", facing=[1, 0], basis="design"),
            dict(name="EastShelterWing", rect=[152, 160, 24, 64], kind="house", facing=[-1, 0], basis="design"),
        ], walls=[
            dict(name="RefugeNorthWall", rect=[32, 64, 160, 6]),
            dict(name="RefugeWestWall", rect=[32, 64, 6, 256]),
            dict(name="RefugeEastWall", rect=[186, 64, 6, 256]),
            dict(name="RefugeSouthWestWall", rect=[32, 314, 48, 6]),
            dict(name="RefugeSouthEastWall", rect=[144, 314, 48, 6]),
        ])

    # Four fictional hamlets: village locations and production areas are
    # gameplay hypotheses, not a reconstruction of named historical villages.
    village_specs = [
        ("North", "北村 · 稻田农庄", "rice", [384, -384], [464, -304], [384, 128],
         "VillagerNorth", [
             [160, -560, 96, 64], [448, -560, 96, 64],
             [96, -416, 96, 64], [512, -416, 96, 64]],
         [[384, -384], [384, -192], [384, 128]]),
        ("South", "南村 · 河埠渔村", "fishing", [704, 1792], [784, 1840], [384, 1152],
         "VillagerSouth", [
             [512, 1696, 96, 64], [832, 1696, 96, 64],
             [512, 1856, 96, 64], [832, 1856, 96, 64]],
         [[704, 1792], [704, 1632], [704, 1472], [384, 1472], [384, 1152]]),
        ("NorthEast", "东北近村 · 盐户", "salt", [1056, -192], [1232, -272], [384, 128],
         "VillagerEast", [
             [928, -352, 80, 64], [1152, -352, 80, 64],
             [912, -96, 80, 64], [1088, -64, 80, 64]],
         [[1056, -192], [384, -192], [384, 128]]),
        ("SouthEast", "东南近村 · 农渔", "mixed", [1280, 1152], [1456, 1008], [720, 640],
         "VillagerSouthEast", [
             [1120, 1152, 80, 64], [1328, 1024, 80, 64],
             [1408, 1088, 64, 64], [1120, 1280, 80, 64]],
         [[1280, 1152], [1248, 1152], [1248, 960], [896, 960],
          [896, 824], [896, 640], [720, 640]]),
    ]
    for name, label, kind, assembly, signal_site, entry, route_id, houses, path in village_specs:
        data["villages"].append(dict(name=name, label=label, kind=kind, capacity=3,
            assembly=assembly, signal_site=signal_site, entry=entry, route=route_id, basis="design"))
        for index, rect in enumerate(houses, 1):
            facing = [0, 1 if rect[1] < assembly[1] else -1]
            data["structures"].append(dict(name=f"{name}House{index:02}", rect=rect,
                kind="shed" if name == "NorthEast" and index == 4 else "house",
                village=name, facing=facing, basis="design"))
        marker("Village" + name, label + " · 3人", assembly, "village",
               "玩法推演村址；4处屋舍、生产区与3人集合预留。绿色路线只预演，不生成乡民。", 0)
        if name in ["North", "South"]:
            marker("Entry" + name, "北门入堡点" if name == "North" else "南门入堡点",
                   entry, "entry", "疏散路线的静态安全端点；实际接应计数待系统接入。", 2)
        route(route_id, label + "疏散", path, "villager", [1, 2, 3, 4, 5])

    road("NorthVillageLane", [[384, -480], [384, -192]], 48)
    road("NorthVillageCross", [[224, -448], [480, -448]], 32)
    road("SouthVillageLane", [[704, 1920], [704, 1472]], 48)
    road("SouthVillageCross", [[608, 1792], [992, 1792]], 40)
    road("SaltVillageLane", [[1056, -192], [1056, -64]], 40)
    # Narrow access for the salt village's daytime workers, upstream of the old
    # attack crossing. It is ordinary walkable ground, not faction-only terrain.
    salt_field_lane = [[1248, -192], [1504, -192], [1840, -192]]
    road("SaltFieldFootpath", salt_field_lane, 32)
    bridge("SaltFieldFootbridge", [1472, -208, 64, 32])
    salt_village = next(v for v in data["villages"] if v["name"] == "NorthEast")
    salt_village["day_work_paths"] = [
        [[1248, -192], [1504, -192], [x, -192]] for x in [1712, 1760, 1808]
    ]
    marker("SaltFieldAccess", "盐田劳作小道", [1584, -224], "landmark",
           "盐户村白天劳作通路；窄桥跨东排水渠，接盐池南岸。", 1)
    road("MixedVillageLane", [[1280, 1152], [1248, 1152]], 40)
    bridge("SouthVillageBridge", [672, 1552, 64, 64])
    marker("SouthVillageWaiting", "桥头等待点", [704, 1632], "checkpoint",
           "南村撤离须过河桥；只预留等待位置，不执行排队或疏散。", 2)
    for index, rect in enumerate([[-192, -544, 224, 160], [-192, -320, 224, 96]]):
        rectangle(f"NorthRicePaddy{index:02}", "field", rect)
    rectangle("MixedVillagePaddy", "field", [1312, 1280, 128, 96])

    for village, kind, rects in [
        ("North", "hay", [[272, -544, 48, 32], [112, -288, 48, 32]]),
        ("South", "net", [[960, 1696, 48, 32], [960, 1856, 48, 32]]),
        ("South", "boat", [[1060, 1728, 24, 64], [1060, 1824, 24, 48]]),
        ("South", "dock", [[992, 1808, 80, 24]]),
        ("NorthEast", "salt", [[1040, -480, 96, 64], [1024, -64, 32, 24]]),
        ("NorthEast", "wood", [[1184, -480, 64, 32]]),
        ("SouthEast", "vegetables", [[1088, 1376, 96, 48]]),
        ("SouthEast", "boat", [[1492, 1312, 24, 48]]),
        ("SouthEast", "dock", [[1432, 1344, 80, 24]]),
    ]:
        for index, rect in enumerate(rects, 1):
            data["props"].append(dict(name=f"{village}{kind.title()}{index:02}", rect=rect,
                kind=kind, village=village, basis="design"))

    # Standalone countryside details do not become new villages or change the
    # established hamlets' labour points. Only tree footprints block movement.
    for index, (x, y) in enumerate([
        (1552, -560), (1584, -432), (1568, -112), (1824, -128),
        (2016, -608), (2160, -112), (2432, -608), (2496, -128),
        (2816, -112), (2864, -608), (2960, -544), (2976, -352),
    ], 1):
        rect = [x, y, 32, 40]
        data["props"].append(dict(name=f"NorthGrove{index:02}", kind="tree", rect=rect,
            blocking=True, decorative=False, basis="design"))
    for kind, name, rect in [
        ("dock", "EstuaryDock", [1664, 1824, 128, 32]),
        ("boat", "EstuaryBoat01", [1728, 1900, 28, 60]),
        ("boat", "EstuaryBoat02", [1872, 1936, 32, 72]),
        ("net", "EstuaryNet01", [1616, 1760, 64, 40]),
        ("net", "EstuaryNet02", [1712, 1760, 64, 40]),
        ("reeds", "EstuaryReeds01", [1904, 1776, 64, 40]),
        ("reeds", "EstuaryReeds02", [2240, 1632, 72, 32]),
        ("reeds", "EstuaryReeds03", [2768, 1552, 72, 48]),
        ("salt", "NorthernSaltStack01", [1936, -416, 32, 48]),
        ("salt", "NorthernSaltStack02", [2256, -416, 32, 48]),
        ("salt", "NorthernSaltStack03", [2576, -416, 32, 48]),
    ]:
        data["props"].append(dict(name=name, kind=kind, rect=rect,
            blocking=False, decorative=True, basis="design"))
    estuary_village_lane = [[992, 1792], [1024, 1792], [1024, 1696], [1664, 1696]]
    road("EstuaryVillageLane", estuary_village_lane, 40)
    bridge("EstuaryFishingBridge", [1040, 1664, 64, 64])
    bridge("EstuaryVillageBridge", [1472, 1664, 64, 64])

    for name, label, point, kind, detail, priority in [
        ("FrontierInnerBridgehead", "内渠桥后布防地", [1808, 896], "signal_site",
         "可建干地；桥前道路可设拒马，桥面保持通行。", 1),
        ("FrontierMiddleSignal", "田路中继地", [2032, 896], "signal_site",
         "干地可建传警设施，衔接内外两渠的前沿阵地。", 1),
        ("FrontierOuterBridgehead", "外渠前哨地", [2544, 768], "signal_site",
         "可建前哨与箭塔；经田路支援后可向内渠退守。", 1),
        ("FrontierFieldsLabel", "东侧田路 · 双渠桥头", [2240, 672], "terrain",
         "田路、水网及桥头均为玩法推演；两侧留有可建干地。", 0),
        ("FrontierWaterIntake", "北侧引水渠", [2112, 112], "landmark",
         "从既有东排水道上段分水，接通两条田间纵渠；供水关系为玩法推演。", 1),
        ("FrontierWaterReturn", "田渠退水口", [2016, 1632], "landmark",
         "两渠南端汇入南侧集水渠，回接东排水道下游后排向河口，不以潮水灌田。", 1),
        ("NorthernSaltPans", "北缘盐田与疏林", [2240, -592], "terrain",
         "盐池、干堤与树丛为玩法设计，不定位历史盐田。", 0),
        ("EstuaryLabel", "南侧河口 · 推演", [2368, 1856], "terrain",
         "南村水道向东汇入河口；图示岸线不作为1560年海岸线复原。", 0),
        ("EstuaryDockLabel", "河口小木埠", [1744, 1800], "landmark",
         "沿岸小码头、渔船和晒网；码头不替代可通行桥。", 1),
    ]:
        marker(name, label, point, kind, detail, priority)

    gate_detail = "玩法比例：门位、门宽已为通行和多门支援调整，不是历史测绘位置。"
    for name, label, p in [("GateEast", "东 · 环海门", [768, 640]),
                            ("GateSouth", "南 · 迎川门", [384, 1280]),
                            ("GateWest", "西 · 镇山门", [0, 640]),
                            ("GateNorth", "北 · 通市门", [384, 0])]:
        marker(name, label, p, "gate", gate_detail, 0)
    marker("Barbican", "扩大瓮城 · 8×10格", [896, 512], detail="双门错位，门桥净宽保留；瓮城面积用于交火与接应。")
    marker("GateEastOuter", "瓮城外门", [896, 800], "gate", "南侧外门，与内门形成转折。", 2)
    for prefix, y in [("North", 0), ("South", 1280)]:
        for suffix, x in [("Upper", 224), ("Lower", 540)]:
            marker("Water" + prefix + suffix, ("北" if y == 0 else "南") +
                   ("上" if suffix == "Upper" else "下") + "水门", [x, y],
                   "water_gate", "水闸阻挡陆上单位，河道保留南北连通关系。", 2)
    for suffix, y in [("North", 352), ("South", 960)]:
        marker("Wicket" + suffix, "出耕小门", [0, y], "wicket", "出耕小门的位置与开口已按玩法调整。", 2)
    for name, label, p, kind, detail, priority in [
        ("Core", "宗祠避难院", [144, 272], "core", "宗祠、收容院与旗台共用核心耐久；旗台为传警主信号源。核心被毁则城堡失守。", 0),
        ("RefugeGate", "避难院南门", [112, 320], "landmark", "院门净宽2格，通向街桥；院落位置和形制为玩法设计。", 2),
        ("RefugeArrival", "院内收容 · 12席", [112, 240], "landmark", "床位和收容容量示意；真实乡民与统计待接入，过城门已入堡，不在此重复计数。", 2),
        ("PlayerSpawn", "巡查起点", [688, 640], "player", "可经东门、瓮城与外桥巡查。", 3),
        ("EnemySpawnEast", "东侧来敌", [2944, 960], "enemy", "抽象陆路来敌入口，不代表历史登陆点。", 1),
        ("NorthFieldLaneEnd", "北侧田路", [2944, 256], "terrain", "旧北侧公路桥已拆，北门分压出兵路线停用。", 2),
        ("EnemySpawnSouth", "东南支路", [2944, 1216], "enemy", "河口北侧堤道接近，通往南侧分压路。", 2),
        ("VillagerSpawn", "东北村集合点", [1056, -192], "villager", "兼容出生标记；四村分别配置各自集合点及路线。", 3),
        ("GuidanceCheckpoint", "接应检查点", [1248, 448], "checkpoint", "等待传警引导的预留位置。", 1),
        ("GateWaitingPoint", "门外等待点", [896, 824], "checkpoint", "外桥内岸、外门之外的等候点。", 2),
        ("EntryPoint", "入堡判定点", [720, 640], "entry", "通过东门后判定入堡。", 2),
        ("UpperCanalLabel", "上河", [224, 832], "terrain", "保留南北贯通水系，宽度为玩法尺度。", 0),
        ("LowerCanalLabel", "下河", [540, 832], "terrain", "河岸、桥梁与通道均保留可读宽度。", 0),
        ("RidgeLabel", "西侧山麓 · 推演", [-600, 448], "terrain", "推演地形，轮廓不对应实测等高线。", 0),
        ("FieldsLabel", "田路 / 水网", [-224, 1040], "terrain", "只保留参与通行与布防选择的田块。", 0),
        ("WetlandLabel", "河口湿地 · 推演", [2864, 1488], "terrain", "湿地禁建，具体历史岸线未定。", 0),
        ("SeaDirection", "河口向东通海 →", [2848, 1792], "terrain", "图外海岸，不能据此定位1560年海岸线。", 0),
        ("InnerFieldsLabel", "自救田", [656, 1120], "terrain", "堡内耕地保留为少量识别性地块。", 0),
    ]:
        marker(name, label, p, kind, detail, priority, "inferred" if name in ["RidgeLabel", "WetlandLabel", "SeaDirection"] else "design")

    east_path = frontier_prefixes["East"] + [[1248, 960], [896, 960], [896, 800],
                [896, 640], [720, 640], [640, 640]]
    route("CoastalRaid", "前两夜 · 沿海侵扰", frontier_prefixes["East"] +
          [[1248, 960], [1248, 448], [1248, -192], [1056, -192]], "enemy", [1, 2])
    route("EastProbe", "第二夜 · 门外试探", frontier_prefixes["East"] +
          [[1248, 960], [896, 960], [896, 824]], "enemy", [2])
    east_inside = [[384, 640], [112, 640], [112, 448], [112, 320], [112, 272], [144, 272]]
    north_inside = [[384, 448], [112, 448], [112, 320], [112, 272], [144, 272]]
    south_inside = [[384, 640], [112, 640], [112, 448], [112, 320], [112, 272], [144, 272]]
    route("EastAssault", "东门主攻 → 宗祠核心", east_path + east_inside, "enemy", [3, 4, 5])
    route("SouthAssault", "南门分压", frontier_prefixes["South"] + [[1248, 1216], [1248, 1472],
          [384, 1472], [384, 1152]] + south_inside, "enemy", [4, 5])
    route("RerouteEastToSouth", "城外道路改道", [[1248, 960], [1248, 1216],
          [1248, 1472], [384, 1472], [384, 1152]] + south_inside, "reroute", [4, 5])
    route("WestInfiltration", "西侧小股绕袭", [[-448, 1472], [-144, 1472],
          [-144, 960], [96, 960], [80, 960], [80, 640], [112, 640], [112, 448],
          [112, 320], [112, 272], [144, 272]], "reroute", [5])
    for suffix, start, interior in [
        ("East", [720, 640], [[640, 640]] + east_inside[:-1]),
        ("North", [384, 128], north_inside[:-1]),
        ("South", [384, 1152], south_inside[:-1]),
    ]:
        route("RefugeFrom" + suffix, "入堡后 → 避难院", [start] + interior,
              "refuge", [1, 2, 3, 4, 5])
        data["routes"][-1]["counts_as_rescue"] = False
    approach_specs = [
        ("WallApproachNorth", "北墙外岸接近", [[1248, 256], [1248, 336], [920, 336]]),
        ("WallApproachSouth", "南墙外岸接近", [[1248, 960], [920, 960], [920, 944]]),
        ("WallApproachBarbicanNorth", "瓮城北侧射目标", [[1248, 960], [1248, 624], [1144, 624]]),
        ("WallApproachBarbicanSouth", "瓮城南侧射目标", [[1248, 960], [1248, 656], [1144, 656]]),
    ]
    for name, label, vertices in approach_specs:
        route(name, label, vertices, "enemy", [4, 5])
        data["routes"][-1].update(spawn_enabled=False, purpose="fire_test")
        road(name + "Lane", vertices, 40)
        # Preserve the existing scene's hand-adjusted southern target marker.
        target = [921, 942] if name == "WallApproachSouth" else vertices[-1]
        marker(name + "Target", "侧射验证目标", target, "enemy",
               "仅用于检查突出敌台射界；该支路不生成正式波次敌军。", 2)

    data["roads"] = merge_road_segments(data["roads"])

    graph_nodes = {
        "east_spawn": [2944, 960], "east_old_spawn": [1920, 960],
        "north_spawn": [2944, 256], "north_old_spawn": [1920, 256],
        "south_spawn": [2944, 1216], "south_old_spawn": [1920, 1216],
        "east_junction": [1248, 960],
        "north_junction": [1248, 256], "north_field_end": [1664, 256],
        "south_junction": [1248, 1216],
        "north_turn": [1248, -192], "north_bridge": [384, -192], "north_inside": [384, 128],
        "south_turn": [1248, 1472], "south_bridge": [384, 1472], "south_inside": [384, 1152],
        "barbican_approach": [896, 960], "outer_gate": [896, 800],
        "barbican_yard": [896, 640], "inner_gate": [768, 640], "east_inside": [640, 640],
        "inner_cross": [384, 640], "north_cross": [384, 448],
        "refuge_north_turn": [112, 448], "refuge_turn": [112, 640],
        "refuge_entry": [112, 320], "refuge_arrival": [112, 272], "core": [144, 272],
    }
    data["graph"]["nodes"] = graph_nodes
    data["graph"]["edges"] = [
        ["east_old_spawn", "east_junction"], ["east_junction", "north_junction"],
        ["north_old_spawn", "north_field_end"], ["south_old_spawn", "south_junction"],
        ["east_junction", "south_junction"], ["north_junction", "north_turn"],
        ["north_turn", "north_bridge"], ["north_bridge", "north_inside"],
        ["south_junction", "south_turn"], ["south_turn", "south_bridge"],
        ["south_bridge", "south_inside"], ["east_junction", "barbican_approach"],
        ["barbican_approach", "outer_gate"], ["outer_gate", "barbican_yard"],
        ["barbican_yard", "inner_gate"], ["inner_gate", "east_inside"],
        ["east_inside", "inner_cross"], ["inner_cross", "refuge_turn"],
        ["refuge_turn", "refuge_entry"], ["refuge_entry", "refuge_arrival"], ["refuge_arrival", "core"],
        ["north_inside", "north_cross"], ["north_cross", "refuge_north_turn"],
        ["refuge_north_turn", "refuge_entry"], ["south_inside", "inner_cross"],
    ]
    # Keep village lanes and wall approaches reachable in future graph decisions.
    graph_routes = [("village_" + entry[0], entry[-1]) for entry in village_specs]
    graph_routes += [("approach_" + str(index), entry[-1])
                     for index, entry in enumerate(approach_specs)]
    graph_routes += [("frontier_" + side.lower(), path)
                     for side, path in frontier_prefixes.items()]
    graph_routes += [("lateral_" + str(index), path)
                     for index, path in enumerate(frontier_laterals)]
    graph_routes += [("estuary_village", [[704, 1792]] + estuary_village_lane)]
    graph_routes += [("salt_field_access", [[1056, -192]] + salt_field_lane)]
    for prefix, path in graph_routes:
        previous = None
        for index, point in enumerate(path):
            node_id = next((key for key, value in graph_nodes.items() if value == point),
                           f"{prefix}_{index}")
            graph_nodes[node_id] = point
            if previous is not None:
                edge = [previous, node_id]
                if edge not in data["graph"]["edges"]:
                    data["graph"]["edges"].append(edge)
            previous = node_id
    # A village junction may lie inside an older road edge. Split there so
    # graph-based rerouting can actually turn into the new evacuation lanes.
    edges, seen = [], set()
    for start, end in data["graph"]["edges"]:
        a, b = graph_nodes[start], graph_nodes[end]
        dx, dy = b[0] - a[0], b[1] - a[1]
        ordered = []
        for node_id, p in graph_nodes.items():
            projection = (p[0] - a[0]) * dx + (p[1] - a[1]) * dy
            if (p[0] - a[0]) * dy == (p[1] - a[1]) * dx and 0 <= projection <= dx * dx + dy * dy:
                ordered.append((projection, node_id))
        ordered.sort()
        for (_, first), (_, second) in zip(ordered, ordered[1:]):
            key = frozenset([first, second])
            if first != second and key not in seen:
                seen.add(key)
                edges.append([first, second])
    data["graph"]["edges"] = edges
    data["zones"] = [dict(name="WesternSlopeHypothesis", label="山麓范围推演",
        points=[[-736, -576], [-432, -576], [-400, 1984], [-736, 1984]], basis="inferred"),
        dict(name="EasternLowlandHypothesis", label="滨海低地推演",
        points=[[1568, -576], [3008, -576], [3008, 1984], [1568, 1984]], basis="design"),
        dict(name="NorthernSaltBoundary", label="盐田与疏林边界推演",
        points=[[1536, -624], [3040, -624], [3040, 64], [1536, 64]], basis="design"),
        dict(name="EasternFrontierFields", label="田路水网前沿推演",
        points=[[1568, 160], [3008, 160], [3008, 1504], [1568, 1504]], basis="design"),
        dict(name="SouthernEstuaryHypothesis", label="南村河口与小木埠推演",
        points=[[1408, 1600], [3008, 1504], [3008, 2016], [1408, 2016]], basis="design")]
    return data

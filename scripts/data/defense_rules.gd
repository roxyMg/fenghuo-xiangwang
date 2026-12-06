class_name DefenseRules
extends RefCounted
## Provisional shared tuning only; purchases, levels and timers belong to the run.

const BUILD_COSTS := {"arrow": 5, "signal": 3, "tiger": 8, "barricade": 3, "barracks": 8}
const BUILD_FOOTPRINTS := {"arrow": Vector2i.ONE, "signal": Vector2i.ONE,
	"tiger": Vector2i(1, 2), "barricade": Vector2i.ONE, "barracks": Vector2i(3, 3)}
const ARROW_RANGE: float = 256.0

const TIGER_MAX_HEALTH: int = 90
const TIGER_DAMAGE: int = 8
const TIGER_RANGE: float = 176.0
const TIGER_INTERVAL: float = 3.5
const TIGER_HALF_ANGLE_DEGREES: float = 45.0
const TIGER_IGNITION_SECONDS: float = 0.35

const PLATFORM_UPGRADE_COSTS: Array[int] = [6, 10]
const PLATFORM_RANGE_BONUSES: Array[float] = [0.0, 32.0, 64.0]
const PLATFORM_DAMAGE_BONUSES: Array[int] = [0, 2, 4]
const REFUGE_UPGRADE_COST: int = 10

const FOCUS_RADIUS: float = 128.0
const FOCUS_DURATION: float = 8.0
const FOCUS_COOLDOWN: float = 30.0

class_name WaveSchedule
extends RefCounted
## Pure configuration validation. No session state, timers, scenes or file writes.

const VERSION: int = 1
const MAX_ROWS: int = 300
const MAX_ITEMS_PER_NIGHT: int = 300
const MAX_COUNT: int = 100
const MIN_INTERVAL: float = 0.1
const MAX_INTERVAL: float = 30.0
const MAX_DELAY: float = 120.0


## Returns copied normalized rows, or one readable error without partial data.
static func normalize_rows(value: Variant, kinds: PackedStringArray,
		routes_by_kind: Dictionary) -> Dictionary:
	if not value is Array:
		return _failure("批次必须是数组。")
	if value.size() > MAX_ROWS:
		return _failure("单夜最多%d批。" % MAX_ROWS)
	var rows: Array[Dictionary] = []
	var total := 0
	for index in range(value.size()):
		var raw: Variant = value[index]
		var prefix := "第%d批：" % (index + 1)
		if not raw is Dictionary:
			return _failure(prefix + "批次必须是对象。")
		for key in ["kind", "route_id", "count", "interval", "delay"]:
			if not raw.has(key):
				return _failure(prefix + "缺少字段 %s。" % key)
		if not raw["kind"] is String or str(raw["kind"]) not in kinds:
			return _failure(prefix + "兵种未注册或不可用。")
		var kind: String = raw["kind"]
		if not raw["route_id"] is String \
				or raw["route_id"] not in routes_by_kind.get(kind, []):
			return _failure(prefix + "路线不存在、已停用或不适合该兵种。")
		if not _number(raw["count"]) or float(raw["count"]) < 1.0 \
				or float(raw["count"]) > MAX_COUNT \
				or floorf(float(raw["count"])) != float(raw["count"]):
			return _failure(prefix + "数量须为1至%d的整数。" % MAX_COUNT)
		if not _number(raw["interval"]) or float(raw["interval"]) < MIN_INTERVAL \
				or float(raw["interval"]) > MAX_INTERVAL:
			return _failure(prefix + "批内间隔须为0.1至30秒。")
		if not _number(raw["delay"]) or float(raw["delay"]) < 0.0 \
				or float(raw["delay"]) > MAX_DELAY:
			return _failure(prefix + "批前等待须为0至120秒。")
		total += int(raw["count"])
		if total > MAX_ITEMS_PER_NIGHT:
			return _failure("单夜出兵项合计最多%d；载具按组计算。" % MAX_ITEMS_PER_NIGHT)
		rows.append({"kind":kind, "route_id":str(raw["route_id"]),
			"count":int(raw["count"]), "interval":float(raw["interval"]),
			"delay":float(raw["delay"])})
	return {"ok":true, "rows":rows, "error":""}


## Profiles include every night exactly once; loading is an all-or-nothing operation.
static func normalize_profile(value: Variant, total_nights: int,
		kinds: PackedStringArray, routes_by_kind: Dictionary) -> Dictionary:
	if not value is Dictionary:
		return _failure("配置必须是JSON对象。")
	if not _number(value.get("version")) or float(value["version"]) != VERSION:
		return _failure("不支持的波次配置版本，当前版本为1。")
	var nights: Variant = value.get("nights")
	if not nights is Array or nights.size() != total_nights:
		return _failure("配置必须完整包含%d夜。" % total_nights)
	var normalized: Dictionary = {}
	for raw in nights:
		if not raw is Dictionary or not _number(raw.get("night")):
			return _failure("夜次项必须包含整数night和rows数组。")
		var number := float(raw["night"])
		if number < 1.0 or number > total_nights or floorf(number) != number:
			return _failure("夜次必须为1至%d的整数。" % total_nights)
		var night := int(number)
		if normalized.has(night):
			return _failure("第%d夜重复。" % night)
		var result := normalize_rows(raw.get("rows"), kinds, routes_by_kind)
		if not result["ok"]:
			return _failure("第%d夜，%s" % [night, result["error"]])
		normalized[night] = result["rows"]
	var result_nights: Array[Dictionary] = []
	for night in range(1, total_nights + 1):
		result_nights.append({"night":night, "rows":normalized[night]})
	return {"ok":true, "profile":{"version":VERSION, "nights":result_nights}, "error":""}


static func _number(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value))


static func _failure(message: String) -> Dictionary:
	return {"ok":false, "error":message}

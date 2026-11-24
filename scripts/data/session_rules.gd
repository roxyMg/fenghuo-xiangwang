class_name SessionRules
extends Resource
## Shared configuration only. Per-run values belong to GameSession.

@export_range(1, 10, 1) var total_nights: int = 5
@export_range(0, 100, 1) var initial_materials: int = 12
## Provisional income; balance after the first complete playable night.
@export_range(0, 100, 1) var daily_materials: int = 6
@export_range(8, 128, 1) var grid_size: int = 32
@export_range(0, 100, 1) var total_villagers: int = 12
@export_range(0, 100, 1) var rescue_goal: int = 8

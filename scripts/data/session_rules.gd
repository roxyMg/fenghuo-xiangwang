class_name SessionRules
extends Resource
## Shared configuration only. Per-run values belong to GameSession.

@export_range(1, 10, 1) var total_nights: int = 5
@export_range(0, 100, 1) var initial_materials: int = 24
## Provisional income; balance after the first complete playable night.
@export_range(0, 100, 1) var daily_materials: int = 12
@export_range(8, 128, 1) var grid_size: int = 32
@export_range(0, 100, 1) var total_villagers: int = 12
@export_range(0, 100, 1) var rescue_goal: int = 8
@export_range(1, 100, 1) var lumber_materials_per_worker: int = 4
@export_range(0.1, 120.0, 0.1) var lumber_away_seconds: float = 12.0
@export_range(1.0, 180.0, 1.0) var ally_recovery_seconds: float = 30.0

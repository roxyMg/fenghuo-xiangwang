class_name Archer
extends RangedRaider
## A bow trades low single-shot damage for a quicker, visible firing cycle.


func _init() -> void:
	body_color = Color("85a35d")
	max_health = 16
	speed = 76.0
	ranged_damage = 6
	ranged_range = 176.0
	aim_duration = 0.65
	reload_duration = 0.85
	projectile_speed = 300.0
	alert_radius = 208.0
	chase_leash = 240.0
	melee_damage = 4
	melee_range = 26.0
	melee_windup = 0.35
	melee_interval = 1.1


func _get_enemy_kind() -> String:
	return "archer"


func _get_display_name() -> String:
	return "弓手"


func get_attack_description() -> String:
	return "黄绿球持弓；张弓时锁定射线，箭矢直飞可横移躲开。贴身牵制后改用短刀。"

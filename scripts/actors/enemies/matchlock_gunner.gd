class_name MatchlockGunner
extends RangedRaider
## A committed matchlock shot leaves an explicit, stationary loading window.


func _init() -> void:
	body_color = Color("697d96")
	max_health = 18
	speed = 70.0
	ranged_damage = 14
	ranged_range = 208.0
	aim_duration = 1.0
	reload_duration = 3.0
	projectile_speed = 700.0
	alert_radius = 240.0
	chase_leash = 272.0
	melee_damage = 4
	melee_range = 26.0
	melee_windup = 0.35
	melee_interval = 1.1


func _get_enemy_kind() -> String:
	return "matchlock_gunner"


func _get_display_name() -> String:
	return "鸟铳手"


func _is_matchlock() -> bool:
	return true


func get_attack_description() -> String:
	return "持火绳长铳；锁向瞄准1秒后射击，火光与烟雾后站定装填3秒。横移避开枪线，装填时接近。"

class_name Stats
extends RefCounted
## 单个角色的整场数据。

var shots := 0
var hits := 0
var heads := 0            # 命中头部的次数
var dmg := 0
var head_kills := 0
var plants := 0
var defuses := 0
var multi := [0, 0, 0, 0, 0, 0]   # 单回合击杀数 -> 次数（死亡竞赛中为连杀）
var streak := 0
var best_streak := 0
var longest := 0.0        # 最远击杀距离（米）
var guns := {}            # 武器 id -> {shots, hits, heads, kills, dmg}

func gun(id: String) -> Dictionary:
	if not guns.has(id):
		guns[id] = {shots = 0, hits = 0, heads = 0, kills = 0, dmg = 0}
	return guns[id]

func on_shot(id: String) -> void:
	shots += 1
	gun(id).shots += 1

func on_hit(id: String) -> void:
	hits += 1
	gun(id).hits += 1

func on_head(id: String) -> void:
	heads += 1
	gun(id).heads += 1

func on_damage(id: String, n: int) -> void:
	dmg += n
	gun(id).dmg += n

func on_kill(id: String, head: bool, dist: float) -> void:
	gun(id).kills += 1
	if head:
		head_kills += 1
	streak += 1
	best_streak = maxi(best_streak, streak)
	longest = maxf(longest, dist)

func accuracy() -> float:
	return 100.0 * hits / maxi(shots, 1)

class_name RDRng
extends RefCounted
## Deterministic 32-bit xorshift RNG. Same seed -> same sequence on every run,
## independent of Godot's global RNG (required for replays / future PvP lockstep).

var state: int = 2463534242


func _init(seed_value: int = 1) -> void:
	state = (seed_value * 2654435761 + 12345) & 0xFFFFFFFF
	if state == 0:
		state = 2463534242
	for i in 4:
		next_u32()


func next_u32() -> int:
	var x := state
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	state = x & 0xFFFFFFFF
	return state


func next_float() -> float:
	return float(next_u32()) / 4294967296.0


func range_f(a: float, b: float) -> float:
	return a + (b - a) * next_float()


func range_i(a: int, b: int) -> int:
	if b <= a:
		return a
	return a + int(next_u32() % (b - a + 1))


## Returns an index chosen proportionally to non-negative weights (-1 if all zero).
func weighted_pick(weights: Array) -> int:
	var total := 0.0
	for w in weights:
		total += maxf(0.0, float(w))
	if total <= 0.0:
		return -1
	var r := next_float() * total
	for i in weights.size():
		r -= maxf(0.0, float(weights[i]))
		if r <= 0.0:
			return i
	return weights.size() - 1


func shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := range_i(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

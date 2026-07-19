extends Node

## In-memory cache for Supabase responses.
## Mirrors the Supabase.get_phases / get_phase interface so call sites need
## only replace "Supabase." with "CacheManager." — no other changes.

const CACHE_TTL := 300.0  # seconds before an entry is considered stale

var _phases_list : Dictionary = {}          # {"data": Array,      "ts": float}
var _phase_data  : Dictionary = {}          # phase_id → {"data": Dictionary, "ts": float}


# ------------------------------------------------------------------ #
# Public API — same signatures as Supabase autoload
# ------------------------------------------------------------------ #

func get_phases(callback: Callable) -> void:
	var now := Time.get_unix_time_from_system()
	if not _phases_list.is_empty() and (now - _phases_list.get("ts", 0.0)) < CACHE_TTL:
		print("[Cache] HIT  — phases list")
		callback.call(_phases_list["data"])
		return
	print("[Cache] MISS — phases list")
	Supabase.get_phases(func(data):
		if data != null:
			_phases_list = {"data": data, "ts": Time.get_unix_time_from_system()}
		callback.call(data)
	)


func get_phase(phase_id: String, callback: Callable) -> void:
	var now := Time.get_unix_time_from_system()
	if _phase_data.has(phase_id):
		var entry : Dictionary = _phase_data[phase_id]
		if (now - entry.get("ts", 0.0)) < CACHE_TTL:
			print("[Cache] HIT  — phase %s" % phase_id)
			callback.call(entry["data"])
			return
	print("[Cache] MISS — phase %s" % phase_id)
	Supabase.get_phase(phase_id, func(data):
		if data != null:
			_phase_data[phase_id] = {"data": data, "ts": Time.get_unix_time_from_system()}
		callback.call(data)
	)


func peek_phase(phase_id: String) -> Dictionary:
	if _phase_data.has(phase_id):
		return _phase_data[phase_id].get("data", {})
	return {}


func clear() -> void:
	_phases_list.clear()
	_phase_data.clear()
	print("[Cache] Cache invalidado — todas as entradas removidas")

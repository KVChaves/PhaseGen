extends Node

const API_URL = "https://onygmbdxflaqgmacoaca.supabase.co/functions/v1"

# Public anon key — role claim is "anon", RLS restricts it to SELECT only.
# This key is intentionally embedded: Godot exports have no env-var mechanism,
# and the anon key carries no elevated privileges.
const ANON_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9ueWdtYmR4ZmxhcWdtYWNvYWNhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzM1Nzk5NjMsImV4cCI6MjA4OTE1NTk2M30.CLQ2mXngH7yevCL6c6e1DiTN90UeJO4CJHPfxQJqA18"

func _ready() -> void:
	pass

func get_phases(callback: Callable) -> void:
	_fetch("/phases", callback)

func get_phase(phase_id: String, callback: Callable) -> void:
	if not _is_valid_uuid(phase_id):
		push_error("[Supabase] phase_id inválido ou malformado: " + phase_id)
		callback.call(null)
		return
	_fetch("/phase?id=" + phase_id, callback)


# Validates UUID v4 format (8-4-4-4-12 hex chars) to prevent query-string injection.
func _is_valid_uuid(s: String) -> bool:
	if s.length() != 36:
		return false
	const HEX = "0123456789abcdefABCDEF"
	for i in range(36):
		var c := s[i]
		if i in [8, 13, 18, 23]:
			if c != "-":
				return false
		elif HEX.find(c) == -1:
			return false
	return true


func _fetch(endpoint: String, callback: Callable) -> void:
	var http = HTTPRequest.new()
	add_child(http)

	http.request_completed.connect(
		func(result, code, _headers, body):
			http.queue_free()
			if not callback.is_valid():
				return  # caller scene was freed before the request finished
			if result != HTTPRequest.RESULT_SUCCESS or code != 200:
				push_error("[Supabase] Erro %d em: %s" % [code, endpoint])
				callback.call(null)
				return
			var json = JSON.new()
			var err  = json.parse(body.get_string_from_utf8())
			if err != OK:
				push_error("[Supabase] Erro ao parsear JSON")
				callback.call(null)
				return
			callback.call(json.data)
	)

	http.request(API_URL + endpoint, [
		"Authorization: Bearer " + ANON_KEY,
		"apikey: " + ANON_KEY,
	])

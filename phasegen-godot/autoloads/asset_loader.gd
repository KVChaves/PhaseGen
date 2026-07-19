extends Node

# Only images hosted on the project's own Supabase instance are allowed.
# This prevents SSRF if a malicious URL were ever injected into phase data.
const _ALLOWED_ORIGIN = "https://onygmbdxflaqgmacoaca.supabase.co"

# Cache em memória para evitar baixar a mesma imagem duas vezes
var _cache: Dictionary = {}


# ------------------------------------------------------------------ #
# Carrega uma imagem de uma URL e retorna um ImageTexture via callback
# ------------------------------------------------------------------ #
func load_texture(url: String, callback: Callable) -> void:
	if not url.begins_with(_ALLOWED_ORIGIN):
		push_error("[AssetLoader] URL rejeitada (origem não permitida): " + url)
		if callback.is_valid():
			callback.call(null)
		return

	# Retorna do cache se já foi baixado
	if _cache.has(url):
		if callback.is_valid():
			callback.call(_cache[url])
		return

	var http = HTTPRequest.new()
	add_child(http)

	http.request_completed.connect(
		func(result, code, headers, body):
			http.queue_free()
			if not callback.is_valid():
				return   # caller scene was freed before the download finished

			if result != HTTPRequest.RESULT_SUCCESS or code != 200:
				push_error("[AssetLoader] Falha ao baixar: " + url)
				callback.call(null)
				return

			var img = Image.new()
			var err = img.load_png_from_buffer(body)
			if err != OK:
				push_error("[AssetLoader] Falha ao decodificar imagem: " + url)
				callback.call(null)
				return

			var texture = ImageTexture.create_from_image(img)
			_cache[url] = texture
			callback.call(texture)
	)

	http.request(url)


# ------------------------------------------------------------------ #
# Limpa o cache (útil ao trocar de fase)
# ------------------------------------------------------------------ #
func clear_cache() -> void:
	_cache.clear()

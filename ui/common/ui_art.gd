class_name UiArt
extends RefCounted
## Paths for menu art and music. Each path has no extension: the first of
## .webp, .png or .jpg (or .ogg / .mp3 for audio) that exists is used, and
## screens fall back to their built-in placeholder when none does. Drop a file
## in with one of these names and it shows up with no code changes.

const STUDIO_LOGO := "res://assets/ui/splash/studio_logo"
const TITLE_LOGO := "res://assets/ui/menu/title_logo"
const MENU_BACKGROUND := "res://assets/ui/menu/menu_background"
const MENU_MUSIC := "res://assets/audio/music/menu_theme"

const IMAGE_EXTS: Array[String] = ["webp", "png", "jpg"]
const AUDIO_EXTS: Array[String] = ["ogg", "mp3", "wav"]


static func texture(base: String) -> Texture2D:
	return _first(base, IMAGE_EXTS) as Texture2D


static func audio(base: String) -> AudioStream:
	return _first(base, AUDIO_EXTS) as AudioStream


static func _first(base: String, exts: Array[String]) -> Resource:
	for ext in exts:
		var path := "%s.%s" % [base, ext]
		if ResourceLoader.exists(path):
			return load(path)
	return null

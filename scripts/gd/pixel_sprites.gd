class_name PixelSprites
extends RefCounted

const CHARACTER_BASE: Array[String] = [
	"....hhhh....",
	"...hhhhhh...",
	"...hsssssh..",
	"...hsksksh..",
	"...hsssssh..",
	"....ssss....",
	"...tttttt...",
	"..tcttttct..",
	"..tcttttct..",
	"...tttttt...",
	"...pppppp...",
	"...pp..pp...",
	"...pp..pp...",
	"...bb..bb...",
]

const HAT_OVERLAYS := {
	"none": [],
	"cap": [
		"....aaaa....",
		"...aaaaaa...",
		"..aaaaaaaa..",
	],
	"beanie": [
		"....aaaa....",
		"...aaaaaa...",
		"...hhhhhh...",
	],
	"headband": [
		"............",
		"...aaaaaa...",
	],
	"straw": [
		"...aaaaaa...",
		".aaaaaaaaaa.",
		"...hsssssh..",
	],
	"crown": [
		"...a.aa.a...",
		"...aaaaaa...",
	],
}


static var _texture_cache := {}


static func create_character_texture(appearance: Dictionary, scale := 1, highlight := false) -> ImageTexture:
	var cache_key := "%s|%s|%s|%s|%s|%s|%d|%s" % [
		str(appearance.get("hair", "#2b1d14")),
		str(appearance.get("skin", "#f1c27d")),
		str(appearance.get("shirt", "#16a34a")),
		str(appearance.get("accent", "#facc15")),
		str(appearance.get("pants", "#1e3a8a")),
		str(appearance.get("hat", "none")),
		scale,
		"1" if highlight else "0",
	]
	if _texture_cache.has(cache_key):
		return _texture_cache[cache_key]

	var w := 12
	var h := CHARACTER_BASE.size()
	var pad := 1 if highlight else 0
	var img_w := (w + pad * 2) * scale
	var img_h := (h + pad * 2) * scale
	var img := Image.create(img_w, img_h, false, Image.FORMAT_RGBA8)

	var palette := {
		"h": Color(str(appearance.get("hair", "#2b1d14"))),
		"s": Color(str(appearance.get("skin", "#f1c27d"))),
		"k": Color("#111827"),
		"t": Color(str(appearance.get("shirt", "#16a34a"))),
		"c": Color(str(appearance.get("accent", "#facc15"))),
		"p": Color(str(appearance.get("pants", "#1e3a8a"))),
		"b": Color("#1f1612"),
		"a": Color(str(appearance.get("accent", "#facc15"))),
	}

	var hat_name := str(appearance.get("hat", "none"))
	var hat_rows: Array = HAT_OVERLAYS.get(hat_name, [])

	if highlight:
		var glow := Color("#fde047")
		for row in range(h):
			var line := CHARACTER_BASE[row]
			for col in range(w):
				if line[col] != ".":
					for oy in range(-1, 2):
						for ox in range(-1, 2):
							img.fill_rect(Rect2i((col + pad + ox) * scale, (row + pad + oy) * scale, scale, scale), glow)

	for row in range(h):
		var base_line := CHARACTER_BASE[row]
		var hat_line: String = str(hat_rows[row]) if row < hat_rows.size() else ""
		for col in range(w):
			var ch := base_line[col]
			if hat_line.length() > col and hat_line[col] != ".":
				ch = hat_line[col]
			if ch == ".":
				continue
			var color: Color = palette.get(ch, Color.WHITE)
			img.fill_rect(Rect2i((col + pad) * scale, (row + pad) * scale, scale, scale), color)

	var tex := ImageTexture.create_from_image(img)
	_texture_cache[cache_key] = tex
	return tex

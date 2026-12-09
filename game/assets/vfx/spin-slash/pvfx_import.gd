@tool
extends EditorScript
## PVFX Foundry drop-in importer for Godot 4 (CC0 1.0).
##
## Converts any PVFX Foundry `manifest.json` + `sprite-sheet.png` (grid or packed,
## lit or strict, including colour variants) into a Godot 4 `SpriteFrames` `.tres`
## resource with exact frame durations, loop mode, and pixel-accurate pivot offsets.
##
## Quick start:
##   1. Copy a Foundry effect folder (containing `manifest.json` and `sprite-sheet.png`)
##      into your Godot project (e.g. `res://vfx/hit-spark/`).
##   2. Open this script in the Godot Script Editor.
##   3. Set `TARGET_PATH` below to a single `manifest.json` or a folder to batch-import
##      every `manifest.json` beneath it.
##   4. Press Ctrl+Shift+X (macOS: Cmd+Shift+X) or File -> Run.
##
## Set your AnimatedSprite2D texture_filter to Nearest for crisp pixels.

const TARGET_PATH := "res://assets/vfx/spin-slash/manifest.json"


func _run() -> void:
	var manifests: Array[String] = []
	if TARGET_PATH.ends_with(".json"):
		manifests.append(TARGET_PATH)
	else:
		_collect_manifests(TARGET_PATH, manifests)

	if manifests.is_empty():
		push_warning("PVFX: No manifest.json files found under %s" % TARGET_PATH)
		return

	var ok := 0
	for path in manifests:
		if import_manifest(path) != null:
			ok += 1

	EditorInterface.get_resource_filesystem().scan()
	print("PVFX: Imported %d / %d effect(s) from %s" % [ok, manifests.size(), TARGET_PATH])


static func import_manifest(manifest_path: String) -> SpriteFrames:
	var raw := FileAccess.get_file_as_string(manifest_path)
	if raw.is_empty():
		push_error("PVFX: Could not read %s" % manifest_path)
		return null

	var data = JSON.parse_string(raw)
	if typeof(data) != TYPE_DICTIONARY or data.get("schema", "") != "pvfx.fx.export-manifest/1":
		push_error("PVFX: %s is not a pvfx.fx.export-manifest/1 file" % manifest_path)
		return null

	var dir := manifest_path.get_base_dir()
	var frames_data: Array = data.get("frames", [])
	if frames_data.is_empty():
		push_error("PVFX: %s has no frames" % manifest_path)
		return null

	var source_size: Array = data.get("source_size", [64, 64])
	var src_w := float(source_size[0])
	var src_h := float(source_size[1])
	var pivot: Array = data.get("pivot", [src_w * 0.5, src_h * 0.5])
	var anim_name := StringName(String(data.get("program", "default")).get_file())

	var sf := SpriteFrames.new()
	if sf.has_animation(&"default"):
		sf.remove_animation(&"default")
	sf.add_animation(anim_name)
	sf.set_animation_loop(anim_name, data.get("loop_mode", "none") == "loop")

	var first_dur: Dictionary = frames_data[0].get("duration", {"numerator_ms": 60, "denominator": 1})
	var base_ms := maxf(1.0, float(first_dur["numerator_ms"]) / maxf(1.0, float(first_dur["denominator"])))
	sf.set_animation_speed(anim_name, 1000.0 / base_ms)

	var sheet_cache: Dictionary = {}
	for entry in frames_data:
		var sheet: Dictionary = entry["sheet"]
		var img_name := String(sheet["image"])
		if not sheet_cache.has(img_name):
			var tex_path := dir.path_join(img_name)
			var tex := ResourceLoader.load(tex_path) as Texture2D
			if tex == null:
				push_error("PVFX: Could not load sheet texture %s" % tex_path)
				return null
			sheet_cache[img_name] = tex

		var atlas := AtlasTexture.new()
		atlas.atlas = sheet_cache[img_name]
		atlas.filter_clip = true

		var sx := float(sheet["x"])
		var sy := float(sheet["y"])
		var sw := float(sheet["width"])
		var sh := float(sheet["height"])
		var scale := maxf(1.0, float(sheet.get("scale", 1)))
		atlas.region = Rect2(sx, sy, sw, sh)

		# Restore full source canvas bounds via AtlasTexture.margin when frames are trimmed (packed layout).
		var trim = entry.get("trim_bounds", null)
		if trim != null and (sw < src_w * scale or sh < src_h * scale):
			var tx0 := float(trim[0]) * scale
			var ty0 := float(trim[1]) * scale
			atlas.margin = Rect2(tx0, ty0, src_w * scale - sw, src_h * scale - sh)
		elif entry.get("visible_bounds", null) == null:
			atlas.margin = Rect2(0.0, 0.0, src_w * scale - sw, src_h * scale - sh)

		var dur: Dictionary = entry.get("duration", first_dur)
		var frame_ms := float(dur["numerator_ms"]) / maxf(1.0, float(dur["denominator"]))
		sf.add_frame(anim_name, atlas, frame_ms / base_ms)

	var out_path := dir.path_join("%s.tres" % String(anim_name))
	var err := ResourceSaver.save(sf, out_path)
	if err != OK:
		push_error("PVFX: Failed saving %s (err %d)" % [out_path, err])
		return null

	# Offset to center AnimatedSprite2D on the Foundry pivot (when centered = true).
	var offset := Vector2(src_w * 0.5 - float(pivot[0]), src_h * 0.5 - float(pivot[1]))
	print("PVFX: Saved %s (anim '%s', %d frames, offset %s)" % [out_path, anim_name, frames_data.size(), offset])
	return sf


static func _collect_manifests(root: String, out: Array[String]) -> void:
	var dir := DirAccess.open(root)
	if dir == null:
		return
	dir.list_dir_begin()
	while true:
		var name := dir.get_next()
		if name.is_empty():
			break
		if name.begins_with("."):
			continue
		var full := root.path_join(name)
		if dir.current_is_dir():
			_collect_manifests(full, out)
		elif name == "manifest.json":
			out.append(full)
	dir.list_dir_end()

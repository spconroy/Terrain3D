# Tests for Terrain3DMaterial.biome_ground_enabled (PanzerStrike3D #1900).
# Run from the repo root with a Godot 4.6+ binary:
#   godot --headless --path project --script res://tests/test_biome_ground_mode.gd [-- --dump=<file>]
# --dump writes the generated shader with the mode off, to diff against a build without the mode (must be identical).
# Exits with the number of failed checks.
extends SceneTree

const SNIPPET := "res://addons/terrain_3d/shaders/biome_ground.gdshaderinc"

var _fails: int = 0


func _init() -> void:
	await _test()
	print("Failed checks: ", _fails)
	quit(_fails)


func _check(p_ok: bool, p_msg: String) -> void:
	print(("PASS  " if p_ok else "FAIL  ") + p_msg)
	if not p_ok:
		_fails += 1


func _new_terrain(p_material: Terrain3DMaterial) -> Terrain3D:
	var t := Terrain3D.new()
	t.assets = Terrain3DAssets.new()
	t.material = p_material
	t.collision_mode = Terrain3DCollision.DISABLED
	root.add_child(t)
	await process_frame
	return t


# The generated shader text: enabling shader_override snapshots it.
func _code(p_material: Terrain3DMaterial) -> String:
	p_material.shader_override_enabled = false
	p_material.shader_override = null
	p_material.shader_override_enabled = true
	var code: String = p_material.shader_override.code if p_material.shader_override != null else ""
	p_material.shader_override_enabled = false
	p_material.shader_override = null
	return code


func _test() -> void:
	var material := Terrain3DMaterial.new()
	var t: Terrain3D = await _new_terrain(material)
	var off: String = _code(material)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--dump="):
			var f := FileAccess.open(arg.trim_prefix("--dump="), FileAccess.WRITE)
			f.store_string(off)
			f.close()
			print("dumped the mode-off shader to ", arg.trim_prefix("--dump="))
	if not "biome_ground_enabled" in material:
		_check(false, "biome_ground_enabled property exists (this build has no biome ground mode)")
		return
	_check(not material.biome_ground_enabled, "mode is off by default")
	_check(material.biome_ground_shader_path == SNIPPET, "default snippet path is the addon's")
	_check(not off.contains("BIOME_GROUND") and not off.contains("biome_on"), "mode off: no biome blocks and no markers left")
	_check(FileAccess.file_exists(SNIPPET), "the addon ships the snippet")

	material.biome_ground_enabled = true
	var on: String = _code(material)
	_check(on.contains("biome_ground_marker"), "mode on: snippet uniforms are in")
	_check(on.contains("if (biome_on < 0.5) {"), "mode on: stock lookups are wrapped in the skip")
	_check(on.contains("if (biome_on > 0.5) {"), "mode on: biome fragment block is in")
	_check(on.find("biome_ground_marker") < on.find("void fragment()"), "mode on: uniforms come before fragment()")
	_check(on.find("if (biome_on < 0.5) {") < on.find("// 2 - 4 lookups"), "mode on: skip opens before the stock lookups")
	_check(on.rfind("if (biome_on > 0.5) {") > on.find("// normalize accumulated values"), "mode on: biome block comes after the stock blend")
	_check(not on.contains("//INSERT:"), "mode on: no unresolved insert markers")

	material.biome_ground_enabled = false
	_check(_code(material) == off, "mode toggled off again: identical to never enabled")

	material.biome_ground_shader_path = "res://does_not_exist.gdshaderinc"
	material.biome_ground_enabled = true
	var missing: String = _code(material)
	_check(not missing.contains("biome_ground_marker") and not missing.contains("if (biome_on"), "missing snippet: stock shader, no partial blocks")
	material.biome_ground_enabled = false
	material.biome_ground_shader_path = SNIPPET
	t.queue_free()
	await process_frame

	# Set before the node enters the tree, as a saved scene does
	var early := Terrain3DMaterial.new()
	early.biome_ground_enabled = true
	var t2: Terrain3D = await _new_terrain(early)
	_check(_code(early).contains("biome_ground_marker"), "mode set before init: snippet loaded on initialize")
	t2.queue_free()
	await process_frame

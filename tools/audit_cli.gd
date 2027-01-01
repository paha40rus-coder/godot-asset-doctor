extends SceneTree

const Auditor = preload("res://addons/asset_doctor/auditor.gd")

func _initialize() -> void:
	var paths: PackedStringArray = OS.get_cmdline_user_args()
	if paths.is_empty():
		print("Usage: godot --headless --path . --script res://tools/audit_cli.gd -- model.glb [more.gltf ...]")
		quit(2)
		return
	var errors := 0
	for path in paths:
		var result := Auditor.audit(path)
		print(Auditor.format_report(result))
		print("")
		if not result.ok:
			errors += 1
	quit(1 if errors > 0 else 0)

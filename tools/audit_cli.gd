extends SceneTree

const Batch = preload("res://addons/asset_doctor/batch.gd")
const Auditor = preload("res://addons/asset_doctor/auditor.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var paths := PackedStringArray()
	var destination := ""
	var i := 0
	var truncated := false
	var strict := false
	var triangles := Auditor.DEFAULT_TRIANGLES
	var materials := Auditor.DEFAULT_MATERIALS
	var texture_size := Auditor.DEFAULT_TEXTURE_SIZE
	var value_flags := ["--folder", "--csv", "--max-triangles", "--max-materials", "--max-texture-size"]
	while i < args.size():
		var arg := args[i]
		if arg == "--strict":
			strict = true
		elif arg in value_flags:
			i += 1
			if i >= args.size():
				printerr("Missing value for " + arg)
				quit(2)
				return
			var value := args[i]
			if arg == "--folder":
				var found := Batch.collect_folder(value)
				if not String(found.error).is_empty():
					printerr(found.error)
					quit(2)
					return
				paths.append_array(found.paths)
				truncated = truncated or found.truncated
			elif arg == "--csv":
				destination = value
			else:
				if not value.is_valid_int() or int(value) < 1:
					printerr("Expected positive integer for " + arg)
					quit(2)
					return
				match arg:
					"--max-triangles": triangles = int(value)
					"--max-materials": materials = int(value)
					"--max-texture-size": texture_size = int(value)
		elif arg.begins_with("--") or not Batch.is_model_path(arg):
			printerr("Invalid argument: " + arg)
			quit(2)
			return
		else:
			paths.append(arg)
		i += 1
	if paths.is_empty():
		print("Usage: godot --headless --path . --script res://tools/audit_cli.gd -- model.glb [more.gltf ...] [--folder directory] [--csv report.csv] [--max-triangles N] [--max-materials N] [--max-texture-size N] [--strict]")
		quit(2)
		return
	if truncated or paths.size() > Batch.MAX_FILES:
		print("Warning: scanning no more than %d distinct paths." % Batch.MAX_FILES)
	var results := Batch.audit_many(paths, triangles, materials, texture_size)
	for result in results:
		print(Auditor.format_report(result))
		print("")
	print(Batch.summary_text(results))
	if not destination.is_empty():
		# CLI never overwrites an existing report.
		if FileAccess.file_exists(destination):
			printerr("CSV output already exists; choose a different filename.")
			quit(2)
			return
		var code := Batch.write_csv(destination, results)
		if code != OK:
			printerr("CSV export failed: " + error_string(code))
			quit(2)
			return
		print("CSV report saved.")
	var totals := Batch.summarize(results)
	if totals.ERROR > 0:
		quit(1)
	elif strict and (totals.WARN > 0 or truncated or paths.size() > Batch.MAX_FILES):
		quit(3)
	else:
		quit(0)

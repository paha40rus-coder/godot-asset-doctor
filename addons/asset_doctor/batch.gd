@tool
extends RefCounted

const Auditor = preload("res://addons/asset_doctor/auditor.gd")
const MAX_FILES: int = 200

static func is_model_path(path: String) -> bool:
	return path.get_extension().to_lower() in ["glb", "gltf"]

static func collect_folder(path: String) -> Dictionary:
	# Non-recursive: never walks outside the selected folder.
	var dir := DirAccess.open(path)
	if dir == null:
		return {"paths": PackedStringArray(), "error": "Cannot open folder.", "truncated": false}
	var candidates := PackedStringArray()
	for name in dir.get_files():
		if is_model_path(name) and not dir.is_link(name):
			candidates.append(path.path_join(name))
	candidates.sort()
	var truncated := candidates.size() > MAX_FILES
	return {"paths": candidates.slice(0, MAX_FILES), "error": "", "truncated": truncated}

static func normalize_paths(paths: PackedStringArray) -> PackedStringArray:
	var result := PackedStringArray()
	var seen := {}
	for path in paths:
		var clean := path.simplify_path()
		if not seen.has(clean) and is_model_path(clean):
			seen[clean] = true
			result.append(clean)
		if result.size() >= MAX_FILES:
			break
	return result

static func status(result: Dictionary) -> String:
	if not result.ok:
		return "ERROR"
	return "WARN" if not result.warnings.is_empty() else "PASS"

static func summarize(results: Array) -> Dictionary:
	var counts := {"PASS": 0, "WARN": 0, "ERROR": 0, "triangles": 0, "vertices": 0, "bytes": 0}
	for result in results:
		counts[status(result)] += 1
		counts.triangles += result.metrics.triangles
		counts.vertices += result.metrics.vertices
		counts.bytes += result.metrics.file_bytes
	return counts

static func summary_text(results: Array) -> String:
	var s := summarize(results)
	return "%d files | %d pass | %d warnings | %d errors\n%.2f MiB | %d estimated triangles" % [results.size(), s.PASS, s.WARN, s.ERROR, float(s.bytes) / 1048576.0, s.triangles]

static func audit_many(paths: PackedStringArray, triangles: int = Auditor.DEFAULT_TRIANGLES, materials: int = Auditor.DEFAULT_MATERIALS, texture_size: int = Auditor.DEFAULT_TEXTURE_SIZE) -> Array:
	var results: Array = []
	for path in normalize_paths(paths):
		results.append(Auditor.audit(path, triangles, materials, texture_size))
	return results

static func _csv_text(value: String) -> String:
	# Neutralize spreadsheet formulas; store_csv_line handles CSV quoting.
	var stripped := value.strip_edges()
	if not stripped.is_empty() and stripped[0] in ["=", "+", "-", "@"]:
		return "'" + value
	if value.begins_with("\t") or value.begins_with("\r") or value.begins_with("\n"):
		return "'" + value
	return value

static func write_csv(destination: String, results: Array) -> Error:
	if destination.get_extension().to_lower() != "csv":
		return ERR_INVALID_PARAMETER
	for result in results:
		if destination.simplify_path().to_lower() == String(result.path).simplify_path().to_lower():
			return ERR_INVALID_PARAMETER
	var f := FileAccess.open(destination, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_csv_line(PackedStringArray(["asset", "path", "status", "file_bytes", "meshes", "primitives", "vertex_entries", "estimated_triangles", "materials", "textures", "images", "dimensions_checked", "missing_refs", "warning_count", "error_count", "warnings", "errors"]))
	for r in results:
		var m: Dictionary = r.metrics
		f.store_csv_line(PackedStringArray([
			_csv_text(String(r.path).get_file()), _csv_text(String(r.path)), status(r),
			str(m.file_bytes), str(m.meshes), str(m.primitives), str(m.vertices), str(m.triangles), str(m.materials),
			str(m.textures), str(m.images), str(m.image_dimensions_checked), str(m.missing_refs),
			str(r.warnings.size()), str(r.errors.size()),
			_csv_text(" | ".join(PackedStringArray(r.warnings))), _csv_text(" | ".join(PackedStringArray(r.errors)))
		]))
	f.flush()
	var error := f.get_error()
	f.close()
	return error


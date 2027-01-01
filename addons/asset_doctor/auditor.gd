@tool
extends RefCounted

const JSON_LIMIT: int = 32 * 1024 * 1024
const DEFAULT_TRIANGLES: int = 100000
const DEFAULT_MATERIALS: int = 8
const DEFAULT_TEXTURE_SIZE: int = 4096

static func _array(value: Variant) -> Array:
	return value if value is Array else []

static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}

static func _index(value: Variant) -> int:
	if not (value is int or value is float):
		return -1
	if value < 0 or value > 2147483647 or floor(value) != value:
		return -1
	return int(value)

static func _read_document(path: String, result: Dictionary) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		result.errors.append("Cannot open source file.")
		return {}
	var total: int = f.get_length()
	result.metrics.file_bytes = total
	var json_bytes: PackedByteArray
	if path.get_extension().to_lower() == "glb":
		if total < 20:
			result.errors.append("Truncated GLB header.")
			return {}
		var magic := f.get_32()
		var version := f.get_32()
		var declared := f.get_32()
		var chunk_len := f.get_32()
		var chunk_type := f.get_32()
		if magic != 0x46546C67 or version != 2 or declared != total:
			result.errors.append("Invalid GLB magic, container version, or length.")
			return {}
		if chunk_type != 0x4E4F534A or chunk_len == 0 or chunk_len > JSON_LIMIT or chunk_len % 4 != 0 or 20 + chunk_len > total:
			result.errors.append("Invalid or oversized GLB JSON chunk.")
			return {}
		json_bytes = f.get_buffer(chunk_len)
		var offset: int = 20 + chunk_len
		var seen_bin := false
		while offset < total:
			if offset + 8 > total:
				result.errors.append("Truncated GLB chunk header.")
				return {}
			f.seek(offset)
			var n := f.get_32()
			var kind := f.get_32()
			if n % 4 != 0 or offset + 8 + n > total:
				result.errors.append("Invalid GLB chunk length.")
				return {}
			if kind == 0x004E4942:
				if seen_bin:
					result.errors.append("More than one GLB BIN chunk.")
					return {}
				seen_bin = true
				result.bin_offset = offset + 8
				result.bin_size = n
			offset += 8 + n
	elif path.get_extension().to_lower() == "gltf":
		if total > JSON_LIMIT:
			result.errors.append("glTF JSON exceeds 32 MiB safety limit.")
			return {}
		json_bytes = f.get_buffer(total)
	else:
		result.errors.append("Only .glb and .gltf files are supported.")
		return {}
	var parser := JSON.new()
	if parser.parse(json_bytes.get_string_from_utf8()) != OK or not parser.data is Dictionary:
		result.errors.append("Invalid glTF JSON: " + parser.get_error_message())
		return {}
	return parser.data

static func _relative_file(source: String, raw: String) -> String:
	# Never follow remote URIs or references escaping the asset's directory.
	var rel := raw.uri_decode().replace("\\", "/")
	if rel.is_empty() or rel.is_absolute_path() or ":" in rel or "?" in rel or "#" in rel or "%00" in raw.to_lower():
		return ""
	for segment in rel.split("/"):
		if segment == "..":
			return ""
	return source.get_base_dir().path_join(rel).simplify_path()

static func _check_uri(source: String, raw: Variant, label: String, result: Dictionary) -> String:
	if not raw is String:
		result.errors.append(label + ": URI is missing or not a string.")
		return ""
	var uri: String = raw
	if uri.begins_with("data:"):
		result.metrics.embedded_data_uris += 1
		return ""
	var p := _relative_file(source, uri)
	if p.is_empty():
		result.warnings.append(label + ": external/unsafe URI not inspected.")
		result.metrics.unchecked_refs += 1
		return ""
	if not FileAccess.file_exists(p):
		result.errors.append(label + ": missing local dependency.")
		result.metrics.missing_refs += 1
		return ""
	result.metrics.local_refs += 1
	return p

static func _png_dimensions(header: PackedByteArray) -> Vector2i:
	if header.size() < 24 or header.slice(0, 8).hex_encode() != "89504e470d0a1a0a" or header.slice(12, 16).get_string_from_ascii() != "IHDR":
		return Vector2i.ZERO
	var w: int = 0
	var h: int = 0
	for j in range(4):
		w = (w << 8) | int(header[16 + j])
		h = (h << 8) | int(header[20 + j])
	if w <= 0 or h <= 0 or w > 2147483647 or h > 2147483647:
		return Vector2i.ZERO
	return Vector2i(w, h)

static func _jpeg_dimensions(header: PackedByteArray) -> Vector2i:
	if header.size() < 4 or header[0] != 255 or header[1] != 216:
		return Vector2i.ZERO
	var i: int = 2
	while i < header.size():
		if header[i] != 255:
			return Vector2i.ZERO
		while i < header.size() and header[i] == 255:
			i += 1
		if i >= header.size():
			break
		var marker: int = header[i]
		i += 1
		if marker == 0xD9 or marker == 0xDA:
			break
		if marker == 0x01 or (marker >= 0xD0 and marker <= 0xD7):
			continue
		if i + 2 > header.size():
			break
		var segment_size: int = (int(header[i]) << 8) | int(header[i + 1])
		if segment_size < 2 or i + segment_size > header.size():
			break
		if marker in [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF] and segment_size >= 8:
			var height: int = (int(header[i + 3]) << 8) | int(header[i + 4])
			var width: int = (int(header[i + 5]) << 8) | int(header[i + 6])
			if width > 0 and height > 0:
				return Vector2i(width, height)
		i += segment_size
	return Vector2i.ZERO

static func _image_size(source: String, image: Dictionary, doc: Dictionary, result: Dictionary, number: int) -> Vector2i:
	var label := "Image %d" % number
	var path := ""
	var start: int = 0
	var span: int = 128 * 1024
	if image.has("uri"):
		path = _check_uri(source, image.uri, label, result)
	elif image.has("bufferView"):
		var views := _array(doc.get("bufferViews"))
		var idx := _index(image.bufferView)
		if idx < 0 or idx >= views.size():
			result.errors.append(label + ": invalid bufferView reference.")
			return Vector2i.ZERO
		var view := _dict(views[idx])
		var offset := _index(view.get("byteOffset", 0))
		var length := _index(view.get("byteLength"))
		if offset < 0 or length < 0:
			result.errors.append(label + ": invalid bufferView bounds.")
			return Vector2i.ZERO
		# Read a bounded image header only when the image is in GLB's embedded BIN.
		if source.get_extension().to_lower() == "glb" and _index(view.get("buffer")) == 0:
			if offset + length > result.bin_size or result.bin_offset < 0:
				result.errors.append(label + ": bufferView exceeds BIN chunk.")
				return Vector2i.ZERO
			path = source
			start = result.bin_offset + offset
			span = mini(128 * 1024, length)
	else:
		result.errors.append(label + ": no image URI or bufferView.")
	if path.is_empty():
		return Vector2i.ZERO
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or start >= f.get_length():
		return Vector2i.ZERO
	f.seek(start)
	var header := f.get_buffer(mini(span, f.get_length() - start))
	var png := _png_dimensions(header)
	return png if png != Vector2i.ZERO else _jpeg_dimensions(header)

static func audit(source: String, max_triangles: int = DEFAULT_TRIANGLES, max_materials: int = DEFAULT_MATERIALS, max_texture_size: int = DEFAULT_TEXTURE_SIZE) -> Dictionary:
	var result := {
		"path": source, "ok": false, "errors": [], "warnings": [], "primitive_bounds": [], "image_dimensions": [],
		"bin_offset": -1, "bin_size": 0,
		"metrics": {"file_bytes": 0, "meshes": 0, "primitives": 0, "vertices": 0, "triangles": 0, "materials": 0, "images": 0, "textures": 0, "image_dimensions_checked": 0, "local_refs": 0, "missing_refs": 0, "unchecked_refs": 0, "embedded_data_uris": 0}
	}
	var doc := _read_document(source, result)
	if not result.errors.is_empty():
		return result
	if str(_dict(doc.get("asset")).get("version", "")) != "2.0":
		result.errors.append("Only glTF asset version 2.0 is supported.")
		return result
	var accessors := _array(doc.get("accessors"))
	var meshes := _array(doc.get("meshes"))
	var materials := _array(doc.get("materials"))
	var images := _array(doc.get("images"))
	var buffers := _array(doc.get("buffers"))
	result.metrics.meshes = meshes.size()
	result.metrics.materials = materials.size()
	result.metrics.images = images.size()
	result.metrics.textures = _array(doc.get("textures")).size()
	for i in range(buffers.size()):
		var buffer := _dict(buffers[i])
		var needed := _index(buffer.get("byteLength"))
		if needed < 0:
			result.errors.append("Buffer %d: invalid byteLength." % i)
		if buffer.has("uri"):
			var local := _check_uri(source, buffer.uri, "Buffer %d" % i, result)
			if not local.is_empty():
				var b := FileAccess.open(local, FileAccess.READ)
				if b == null or b.get_length() < needed:
					result.errors.append("Buffer %d: local file is shorter than declared." % i)
		elif source.get_extension().to_lower() == "glb" and i == 0:
			if result.bin_offset < 0 or result.bin_size < needed or result.bin_size - needed > 3:
				result.errors.append("Buffer 0: BIN size does not match byteLength.")
		else:
			result.warnings.append("Buffer %d: no URI; payload not inspected." % i)
	for i in range(meshes.size()):
		var mesh := _dict(meshes[i])
		for raw_primitive in _array(mesh.get("primitives")):
			var p := _dict(raw_primitive)
			var label := "Mesh %d primitive %d" % [i, result.metrics.primitives]
			result.metrics.primitives += 1
			var attributes := _dict(p.get("attributes"))
			var position := _index(attributes.get("POSITION"))
			if position < 0 or position >= accessors.size():
				result.errors.append(label + ": invalid POSITION accessor.")
				continue
			var a := _dict(accessors[position])
			var vertices := _index(a.get("count"))
			if vertices < 0:
				result.errors.append(label + ": invalid POSITION count.")
				continue
			result.metrics.vertices += vertices
			var render_count: int = vertices
			if p.has("indices"):
				var indices := _index(p.indices)
				if indices < 0 or indices >= accessors.size():
					result.errors.append(label + ": invalid indices accessor.")
					continue
				render_count = _index(_dict(accessors[indices]).get("count"))
				if render_count < 0:
					result.errors.append(label + ": invalid index count.")
					continue
			var topology := _index(p.get("mode", 4))
			match topology:
				4:
					result.metrics.triangles += floori(float(render_count) / 3.0)
					if render_count % 3 != 0:
						result.warnings.append(label + ": triangle count has a remainder.")
				5, 6:
					result.metrics.triangles += maxi(0, render_count - 2)
				0, 1, 2, 3:
					pass
				_:
					result.warnings.append(label + ": unknown topology.")
			var low := _array(a.get("min"))
			var high := _array(a.get("max"))
			if low.size() == 3 and high.size() == 3 and _numeric_bounds(low, high):
				var size := Vector3(float(high[0]) - float(low[0]), float(high[1]) - float(low[1]), float(high[2]) - float(low[2]))
				result.primitive_bounds.append({"mesh": i, "size": size})
			else:
				result.warnings.append(label + ": missing or invalid local POSITION bounds.")
			if p.has("material") and (_index(p.material) < 0 or _index(p.material) >= materials.size()):
				result.errors.append(label + ": invalid material reference.")
	for i in range(images.size()):
		var dimensions := _image_size(source, _dict(images[i]), doc, result, i)
		if dimensions != Vector2i.ZERO:
			result.metrics.image_dimensions_checked += 1
			result.image_dimensions.append({"index": i, "width": dimensions.x, "height": dimensions.y})
			if maxi(dimensions.x, dimensions.y) > max_texture_size:
				result.warnings.append("Image %d: %dx%d exceeds %d px budget." % [i, dimensions.x, dimensions.y, max_texture_size])
	if result.metrics.triangles > max_triangles:
		result.warnings.append("Triangle budget exceeded (%d > %d)." % [result.metrics.triangles, max_triangles])
	if result.metrics.materials > max_materials:
		result.warnings.append("Material budget exceeded (%d > %d)." % [result.metrics.materials, max_materials])
	if images.size() > result.metrics.image_dimensions_checked:
		result.warnings.append("%d image(s) without PNG/JPEG dimensions; unsupported or oversized headers." % (images.size() - result.metrics.image_dimensions_checked))
	result.ok = result.errors.is_empty()
	return result

static func _numeric_bounds(low: Array, high: Array) -> bool:
	for i in range(3):
		if not (low[i] is int or low[i] is float) or not (high[i] is int or high[i] is float):
			return false
		if not is_finite(float(low[i])) or not is_finite(float(high[i])) or low[i] > high[i]:
			return false
	return true

static func format_report(r: Dictionary) -> String:
	var m: Dictionary = r.metrics
	var lines := PackedStringArray(["GODOT ASSET DOCTOR | 0.1.0", "Asset: " + String(r.path).get_file(), "Status: " + ("PASS" if r.ok and r.warnings.is_empty() else ("WARNINGS" if r.ok else "ERRORS")), "", "File: %.2f MiB" % (float(m.file_bytes) / 1048576.0), "Meshes / primitives: %d / %d" % [m.meshes, m.primitives], "Vertex entries / estimated triangles: %d / %d" % [m.vertices, m.triangles], "Materials / textures / images: %d / %d / %d" % [m.materials, m.textures, m.images], "PNG/JPEG dimensions checked: %d" % m.image_dimensions_checked, "Local / missing / unchecked references: %d / %d / %d" % [m.local_refs, m.missing_refs, m.unchecked_refs], ""])
	for e in r.errors:
		lines.append("ERROR: " + str(e))
	for w in r.warnings:
		lines.append("WARNING: " + str(w))
	for image in r.image_dimensions.slice(0, 30):
		lines.append("Image %d: %dx%d px" % [image.index, image.width, image.height])
	for b in r.primitive_bounds.slice(0, 30):
		var s: Vector3 = b.size
		lines.append("Mesh %d local primitive bounds: %.3f x %.3f x %.3f" % [b.mesh, s.x, s.y, s.z])
	if r.primitive_bounds.size() > 30:
		lines.append("Additional bounds omitted: %d" % (r.primitive_bounds.size() - 30))
	lines.append("")
	lines.append("Read-only metadata check. Counts exclude scene instances, transforms and runtime LOD; not a full glTF validator.")
	return "\n".join(lines)


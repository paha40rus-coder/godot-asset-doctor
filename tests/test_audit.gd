extends SceneTree

const Auditor = preload("res://addons/asset_doctor/auditor.gd")
var failures := 0

func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + label)
	else:
		print("PASS: " + label)

func _initialize() -> void:
	var base := "user://asset_doctor_test_" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(base)
	var doc := {"asset": {"version": "2.0"}, "accessors": [{"count": 3, "type": "VEC3", "componentType": 5126, "min":[0,0,0], "max":[1,2,0]}], "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}]}
	var source := base.path_join("triangle.gltf")
	var f := FileAccess.open(source, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	var r := Auditor.audit(source)
	expect(r.ok and r.metrics.triangles == 1 and r.metrics.vertices == 3, "basic glTF counts")
	expect(r.primitive_bounds.size() == 1 and r.primitive_bounds[0].size == Vector3(1,2,0), "local bounds")
	var glb := base.path_join("triangle.glb")
	var bytes := JSON.stringify(doc).to_utf8_buffer()
	while bytes.size() % 4 != 0:
		bytes.append(32)
	f = FileAccess.open(glb, FileAccess.WRITE)
	f.store_32(0x46546C67)
	f.store_32(2)
	f.store_32(20 + bytes.size())
	f.store_32(bytes.size())
	f.store_32(0x4E4F534A)
	f.store_buffer(bytes)
	f.close()
	r = Auditor.audit(glb, 0)
	expect(r.ok and r.metrics.triangles == 1 and r.warnings.size() > 0, "GLB metadata and budget warning")
	doc.images = [{"uri":"missing.png"},{"uri":"../outside.png"}]
	doc.buffers = [{"uri":"missing.bin","byteLength":12}]
	f = FileAccess.open(source, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	r = Auditor.audit(source)
	expect(not r.ok and r.metrics.missing_refs == 2 and r.metrics.unchecked_refs == 1, "missing files and traversal warning")
	doc.erase("images")
	doc.erase("buffers")
	doc.meshes[0].primitives[0].indices = 99
	f = FileAccess.open(source, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	r = Auditor.audit(source)
	expect(not r.ok and r.errors.size() > 0, "invalid index accessor")
	var bad := base.path_join("bad.glb")
	f = FileAccess.open(bad, FileAccess.WRITE)
	f.store_string("invalid")
	f.close()
	expect(not Auditor.audit(bad).ok, "truncated GLB")
	var png := PackedByteArray([137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,32,0,0,0,0,128])
	expect(Auditor._png_dimensions(png) == Vector2i(8192,128), "PNG header dimensions")
	var jpeg := PackedByteArray([255,216,255,192,0,8,8,0,128,32,0,1])
	expect(Auditor._jpeg_dimensions(jpeg) == Vector2i(8192,128), "JPEG header dimensions")
	print("RESULT: ", "ALL 8 CHECKS PASSED" if failures == 0 else str(failures) + " FAILED")
	quit(0 if failures == 0 else 1)

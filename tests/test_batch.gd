extends SceneTree

const Batch = preload("res://addons/asset_doctor/batch.gd")
var failures := 0

func expect(condition: bool, label: String) -> void:
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _initialize() -> void:
	var folder := "user://asset_doctor_batch_" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(folder)
	var good := folder.path_join("good.gltf")
	var bad := folder.path_join("bad.glb")
	var other := folder.path_join("ignore.txt")
	var f := FileAccess.open(good, FileAccess.WRITE)
	f.store_string('{"asset":{"version":"2.0"},"accessors":[{"count":3,"min":[0,0,0],"max":[1,1,1]}],"meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}')
	f.close()
	f = FileAccess.open(bad, FileAccess.WRITE)
	f.store_string("invalid")
	f.close()
	f = FileAccess.open(other, FileAccess.WRITE)
	f.store_string("not a model")
	f.close()
	var paths := Batch.collect_folder(folder)
	expect(paths.error == "" and paths.paths.size() == 2, "folder finds only model files")
	expect(Batch.normalize_paths(PackedStringArray([good,good,bad,other])).size() == 2, "deduplicates input and ignores unsupported suffix")
	var results := Batch.audit_many(paths.paths)
	var summary := Batch.summarize(results)
	expect(summary.PASS == 1 and summary.ERROR == 1 and summary.triangles == 1, "summary aggregates pass/error and geometry")
	var warning := Batch.audit_many(PackedStringArray([good]),0)
	expect(Batch.status(warning[0]) == "WARN" and Batch.summarize(warning).WARN == 1, "warnings counted separately")
	var csv := folder.path_join("report.csv")
	expect(Batch.write_csv(csv,results) == OK, "CSV saved")
	f = FileAccess.open(csv,FileAccess.READ)
	var header := f.get_csv_line()
	var row1 := f.get_csv_line()
	var row2 := f.get_csv_line()
	f.close()
	expect(header.size() == 17 and row1.size() == 17 and row2.size() == 17, "CSV rows parse with 17 columns")
	expect(Batch.write_csv(good,results) == ERR_INVALID_PARAMETER and FileAccess.file_exists(good), "reject non-CSV destination")
	expect(Batch._csv_text(" =2+2").begins_with("'") and Batch._csv_text("normal") == "normal", "neutralizes spreadsheet formulas")
	var long_list := PackedStringArray()
	for i in range(250):
		long_list.append("res://model_%d.glb" % i)
	expect(Batch.normalize_paths(long_list).size() == 200, "bounded batch size")
	print("RESULT: ", "ALL 9 BATCH CHECKS PASSED" if failures == 0 else str(failures) + " FAILED")
	quit(0 if failures == 0 else 1)


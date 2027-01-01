@tool
extends EditorPlugin

const Auditor = preload("res://addons/asset_doctor/auditor.gd")
const Batch = preload("res://addons/asset_doctor/batch.gd")
var dock: VBoxContainer
var picker: FileDialog
var folder_picker: FileDialog
var save_picker: FileDialog
var report: TextEdit
var summary: Label
var list: ItemList
var triangles: SpinBox
var materials: SpinBox
var texture_size: SpinBox
var choose: Button
var choose_folder: Button
var rescan: Button
var export_csv: Button
var selected_paths := PackedStringArray()
var results: Array = []
var running := false
var folder_truncated := false

func _enter_tree() -> void:
	dock = VBoxContainer.new()
	dock.name = "Asset Doctor"
	dock.custom_minimum_size = Vector2(280, 300)
	var title := Label.new()
	title.text = "3D Asset Doctor 0.2"
	title.add_theme_font_size_override("font_size", 20)
	dock.add_child(title)
	var hint := Label.new()
	hint.text = "Read-only GLB/glTF checks. Choose one or more files, or a folder (top level only)."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dock.add_child(hint)
	triangles = _budget("Triangles", 100000, 100000000, 1000)
	materials = _budget("Materials", 8, 10000, 1)
	texture_size = _budget("Max image side (px)", 4096, 32768, 128)
	choose = Button.new()
	choose.text = "Choose GLB / glTF files"
	dock.add_child(choose)
	choose_folder = Button.new()
	choose_folder.text = "Check folder"
	dock.add_child(choose_folder)
	rescan = Button.new()
	rescan.text = "Re-check with budgets"
	dock.add_child(rescan)
	summary = Label.new()
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.text = "No assets selected."
	dock.add_child(summary)
	list = ItemList.new()
	list.custom_minimum_size.y = 90
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dock.add_child(list)
	report = TextEdit.new()
	report.editable = false
	report.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	report.size_flags_vertical = Control.SIZE_EXPAND_FILL
	report.text = "Select assets. No source files will be modified."
	dock.add_child(report)
	var copy := Button.new()
	copy.text = "Copy selected report"
	dock.add_child(copy)
	export_csv = Button.new()
	export_csv.text = "Export batch CSV"
	export_csv.disabled = true
	dock.add_child(export_csv)
	picker = FileDialog.new()
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	picker.add_filter("*.glb, *.gltf", "glTF 2.0 models")
	dock.add_child(picker)
	folder_picker = FileDialog.new()
	folder_picker.access = FileDialog.ACCESS_FILESYSTEM
	folder_picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dock.add_child(folder_picker)
	save_picker = FileDialog.new()
	save_picker.access = FileDialog.ACCESS_FILESYSTEM
	save_picker.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	save_picker.add_filter("*.csv", "CSV report")
	save_picker.current_file = "asset-doctor-report.csv"
	dock.add_child(save_picker)
	choose.pressed.connect(func(): picker.popup_centered_ratio(0.7))
	choose_folder.pressed.connect(func(): folder_picker.popup_centered_ratio(0.7))
	rescan.pressed.connect(_scan)
	picker.files_selected.connect(_files_selected)
	folder_picker.dir_selected.connect(_folder_selected)
	list.item_selected.connect(_show_result)
	copy.pressed.connect(func(): DisplayServer.clipboard_set(report.text))
	export_csv.pressed.connect(func(): save_picker.popup_centered_ratio(0.7))
	save_picker.file_selected.connect(_save_csv)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)

func _budget(label: String, initial: int, maximum: int, step_value: int) -> SpinBox:
	var row := HBoxContainer.new()
	var text := Label.new()
	text.text = label
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var input := SpinBox.new()
	input.min_value = 1
	input.max_value = maximum
	input.step = step_value
	input.value = initial
	input.custom_minimum_size.x = 100
	row.add_child(input)
	dock.add_child(row)
	return input

func _files_selected(paths: PackedStringArray) -> void:
	folder_truncated = paths.size() > Batch.MAX_FILES
	selected_paths = Batch.normalize_paths(paths)
	_scan()

func _folder_selected(path: String) -> void:
	var discovered := Batch.collect_folder(path)
	if not String(discovered.error).is_empty():
		report.text = discovered.error
		return
	folder_truncated = discovered.truncated
	selected_paths = discovered.paths
	_scan()

func _set_busy(value: bool) -> void:
	running = value
	choose.disabled = value
	choose_folder.disabled = value
	rescan.disabled = value
	triangles.editable = not value
	materials.editable = not value
	texture_size.editable = not value
	export_csv.disabled = value or results.is_empty()

func _scan() -> void:
	if running:
		return
	results.clear()
	list.clear()
	if selected_paths.is_empty():
		summary.text = "No GLB/glTF files selected."
		report.text = "Choose models or a folder containing GLB/glTF files."
		export_csv.disabled = true
		return
	_set_busy(true)
	report.text = "Scanning selected files..."
	var triangle_budget := int(triangles.value)
	var material_budget := int(materials.value)
	var image_budget := int(texture_size.value)
	for i in range(selected_paths.size()):
		summary.text = "Checking %d / %d..." % [i + 1, selected_paths.size()]
		# Yield between assets to keep editor feedback responsive.
		await get_tree().process_frame
		if not is_instance_valid(dock) or not is_inside_tree():
			return
		var r := Auditor.audit(selected_paths[i], triangle_budget, material_budget, image_budget)
		results.append(r)
		var status := Batch.status(r)
		var idx := list.add_item("%s | %s" % [status, String(r.path).get_file()])
		list.set_item_tooltip(idx, String(r.path))
		if status == "ERROR":
			list.set_item_custom_fg_color(idx, Color(1.0, 0.45, 0.45))
		elif status == "WARN":
			list.set_item_custom_fg_color(idx, Color(1.0, 0.76, 0.35))
	summary.text = Batch.summary_text(results)
	if folder_truncated:
		summary.text += "\nLimit: first %d files." % Batch.MAX_FILES
	_set_busy(false)
	if not results.is_empty():
		list.select(0)
		_show_result(0)

func _show_result(index: int) -> void:
	if index >= 0 and index < results.size():
		report.text = Auditor.format_report(results[index])

func _save_csv(path: String) -> void:
	var code := Batch.write_csv(path, results)
	if code == OK:
		summary.text = Batch.summary_text(results) + "\nCSV saved: " + path.get_file()
	else:
		summary.text = Batch.summary_text(results) + "\nCSV export failed: " + error_string(code)

func _exit_tree() -> void:
	if is_instance_valid(dock):
		remove_control_from_docks(dock)
		dock.queue_free()


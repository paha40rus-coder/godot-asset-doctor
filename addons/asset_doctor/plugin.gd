@tool
extends EditorPlugin

const Auditor = preload("res://addons/asset_doctor/auditor.gd")
var dock: VBoxContainer
var picker: FileDialog
var report: TextEdit
var triangles: SpinBox
var materials: SpinBox
var texture_size: SpinBox
var selected_path := ""

func _enter_tree() -> void:
	dock = VBoxContainer.new()
	dock.name = "Asset Doctor"
	dock.custom_minimum_size = Vector2(280, 300)
	var title := Label.new()
	title.text = "3D Asset Doctor"
	title.add_theme_font_size_override("font_size", 20)
	dock.add_child(title)
	var hint := Label.new()
	hint.text = "Read-only pre-import check for GLB/glTF. Adjust budgets for your game."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dock.add_child(hint)
	triangles = _budget("Triangles", 100000, 100000000, 1000)
	materials = _budget("Materials", 8, 10000, 1)
	texture_size = _budget("Max image side (px)", 4096, 32768, 128)
	var choose := Button.new()
	choose.text = "Choose GLB / glTF…"
	dock.add_child(choose)
	var rescan := Button.new()
	rescan.text = "Re-check with budgets"
	dock.add_child(rescan)
	report = TextEdit.new()
	report.editable = false
	report.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	report.size_flags_vertical = Control.SIZE_EXPAND_FILL
	report.text = "Choose a model to begin. No source files will be modified."
	dock.add_child(report)
	var copy := Button.new()
	copy.text = "Copy report"
	dock.add_child(copy)
	picker = FileDialog.new()
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.add_filter("*.glb, *.gltf", "glTF 2.0 models")
	dock.add_child(picker)
	choose.pressed.connect(func(): picker.popup_centered_ratio(0.7))
	rescan.pressed.connect(_scan)
	picker.file_selected.connect(func(path: String): selected_path = path; _scan())
	copy.pressed.connect(func(): DisplayServer.clipboard_set(report.text))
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

func _scan() -> void:
	if selected_path.is_empty():
		report.text = "Choose a GLB or glTF file first."
		return
	var result := Auditor.audit(selected_path, int(triangles.value), int(materials.value), int(texture_size.value))
	report.text = Auditor.format_report(result)

func _exit_tree() -> void:
	if is_instance_valid(dock):
		remove_control_from_docks(dock)
		dock.queue_free()


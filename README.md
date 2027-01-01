# Godot Asset Doctor

A small, read-only Godot 4 editor add-on for checking a 3D asset **before you use it in a scene**.

## What v0.1 checks

- glTF 2.0 JSON and GLB container headers/chunk lengths (bounded JSON reads; no model import required).
- Estimated primitive, vertex-entry and triangle counts, material and texture counts.
- Mesh-local bounds from POSITION accessors, where available.
- Missing local image/buffer references, invalid selected accessor/material references and selected GLB bounds.
- Configurable triangle, material and PNG/JPEG texture-size budgets. Dimensions are read from bounded headers without decoding textures.

## Install / test

1. Copy `addons/asset_doctor` into your Godot 4.4+ project's `addons` folder.
2. Open **Project > Project Settings > Plugins** and enable **Godot Asset Doctor**.
3. In the **Asset Doctor** dock choose a GLB or glTF file. Adjust budgets if needed, re-check, and copy the report.
4. To run the included demo, open this folder's `project.godot` in Godot.

Automated smoke tests: `godot --headless --path . --script res://tests/test_audit.gd`.
Editor-start smoke test: `godot --headless --editor --path . --quit-after 10`.

## Limitations

This is a budget *estimate*, not a substitute for the Khronos glTF Validator or Godot's profiler. Counts are per mesh definition/primitive, not actual scene instances or rendered triangles. Bounds are local accessor data, not world-space dimensions. PNG/JPEG headers only; WebP, KTX2, data URIs and non-GLB embedded image dimensions are not decoded. JPEG headers beyond 128 KiB are reported as unchecked. Remote and parent-directory URIs are reported but not followed. No source file is modified. The demo project is intentionally minimal.

## Specification / references

- [Godot 4.4 editor plugins](https://docs.godotengine.org/en/4.4/tutorials/plugins/editor/making_plugins.html)
- [glTF 2.0 specification](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html)

## Contributing

Try a real asset, share reproducible issues with a small non-confidential example and describe which Godot version you use. Please do not include proprietary assets or credentials. Budget suggestions are project-specific.

## Command line

`godot --headless --path . --script res://tools/audit_cli.gd -- model.glb [more.gltf ...]`

Exit code 1 means at least one asset has errors; warnings are informational.

## Русский

Скопируйте папку addons/asset_doctor в проект Godot, включите плагин в Project Settings > Plugins и выберите GLB/glTF через панель Asset Doctor. Инструмент проверяет исходный файл и не изменяет его. Для отчета в терминале доступна команда выше.


@tool
extends EditorPlugin
## Packs the Kotlin plugin AAR into Android exports (Godot Android plugin v2).
## Copy this folder to res://addons/motion_plugin/ and enable it in Project Settings → Plugins
## (project.godot [editor_plugins]); otherwise the AAR is silently left out of the APK.
## Rebuild the AARs: (cd android-plugin && ./gradlew :plugin:assemble)

const AAR := "motion_plugin/bin/motion-plugin-%s.aar"   ## path relative to res://addons/

var _export_plugin: MotionExportPlugin


func _enter_tree() -> void:
	_export_plugin = MotionExportPlugin.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null


class MotionExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return "MotionPlugin"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		return PackedStringArray([AAR % ("debug" if debug else "release")])

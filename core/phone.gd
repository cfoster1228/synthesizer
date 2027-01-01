extends RefCounted
## Things a phone can do that a computer does differently (or not at all):
## the share sheet, the system file picker, a gentle buzz, screen cut-outs.

## The bridge to Android's own functions; null anywhere else.
static func _android() -> Object:
	if OS.get_name() == "Android" and Engine.has_singleton("AndroidRuntime"):
		return Engine.get_singleton("AndroidRuntime")
	return null


## Set by tests and pictures that want the phone layout on a computer.
static var pretend := false
## The random tester plays: no windows of the phone's own, please.
static var hands_off := false


static func on_phone() -> bool:
	return pretend or OS.get_name() == "Android" or OS.get_name() == "iOS"


static func can_share() -> bool:
	return _android() != null


## Open the share sheet for a file kept in user://. Returns false if it could not.
static func share(path: String, mime: String, title: String) -> bool:
	if hands_off:
		return false
	var runtime := _android()
	if runtime == null:
		return false
	var activity = runtime.getActivity()
	if activity == null:
		return false
	var File = JavaClassWrapper.wrap("java.io.File")
	var Provider = JavaClassWrapper.wrap("androidx.core.content.FileProvider")
	var Intent = JavaClassWrapper.wrap("android.content.Intent")
	if File == null or Provider == null or Intent == null:
		return false
	var file = File.File(ProjectSettings.globalize_path(path))
	var uri = Provider.getUriForFile(activity, String(activity.getPackageName()) + ".fileprovider", file)
	if uri == null:
		return false
	var intent = Intent.Intent(Intent.ACTION_SEND)
	intent.setType(mime)
	intent.putExtra(Intent.EXTRA_STREAM, uri)
	intent.putExtra(Intent.EXTRA_SUBJECT, title)
	intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
	var chooser = Intent.createChooser(intent, title)
	chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
	activity.startActivity(chooser)
	return true


static func has_picker() -> bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)


## Let the person choose a file. `done` is called with the path, or not at all.
## On a phone the path starts with content:// and can be read like any other.
static func pick(title: String, filters: PackedStringArray, done: Callable) -> bool:
	if hands_off:
		return true
	if not has_picker():
		return false
	var start := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	return DisplayServer.file_dialog_show(title, start, "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters,
		func(ok: bool, paths: PackedStringArray, _filter: int):
			if ok and paths.size() > 0:
				done.call_deferred(paths[0])
	) == OK


## Ask where to put a copy of a file, then write it there.
static func save_copy(from: String, name: String, filters: PackedStringArray, done: Callable) -> bool:
	if hands_off:
		return false
	if not has_picker():
		return false
	var start := OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
	return DisplayServer.file_dialog_show("Save " + name, start, name, false, DisplayServer.FILE_DIALOG_MODE_SAVE_FILE, filters,
		func(ok: bool, paths: PackedStringArray, _filter: int):
			if ok and paths.size() > 0:
				done.call_deferred(copy(from, paths[0]))
	) == OK


static func copy(from: String, to: String) -> bool:
	var a := FileAccess.open(from, FileAccess.READ)
	var b := FileAccess.open(to, FileAccess.WRITE)
	if a == null or b == null:
		return false
	while a.get_position() < a.get_length():
		b.store_buffer(a.get_buffer(mini(1 << 20, a.get_length() - a.get_position())))
	b.close()
	return b.get_error() == OK


static func hide_keyboard() -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()


## The part of the screen's height the on-screen keyboard covers, 0 to 1.
static func keyboard_height() -> float:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return 0.0
	return DisplayServer.virtual_keyboard_get_height() / maxf(DisplayServer.window_get_size().y, 1.0)


## A short, light tap you can feel. `strength` runs from 0 to 1.
static func buzz(strength: float = 0.35) -> void:
	if on_phone():
		Input.vibrate_handheld(12, clampf(strength, 0.05, 1.0))

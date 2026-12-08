extends RefCounted
## From PolyDock core/ui_kit/motion. No class_name:
##   const SheetDrag := preload("sheet_drag.gd")
## Grabber drag for glass sheets (v2): follow the finger with an iOS rubber
## band beyond the detents, then spring (with the release velocity) to the
## nearest detent after a 0.18 s velocity projection. Axis: "x" or "y".
##   var drag = SheetDrag.new().attach(grab, sheet, "y", [collapsed_y, expanded_y])
##   drag.detent_changed.connect(func(i): ...)

signal detent_changed(index: int)

const Spring := preload("spring.gd")

## Set false for reduced motion / tests: detents snap without animation.
var motion_enabled := true

var sheet: Control
var axis := "y"
var detents: Array[float] = []
var index := 0
var _dragging := false
var _moved := false
var _start_pointer := 0.0
var _start_value := 0.0
var _v := 0.0
var _last := 0.0
var _last_ms := 0


func attach(grab: Control, p_sheet: Control, p_axis: String, p_detents: Array[float]) -> RefCounted:
	var d := self
	d.sheet = p_sheet
	d.axis = p_axis
	d.detents = p_detents
	d.index = 0
	grab.mouse_filter = Control.MOUSE_FILTER_STOP
	grab.gui_input.connect(d.handle)
	return d


func _value() -> float:
	return sheet.position.y if axis == "y" else sheet.position.x


func _set_value(v: float) -> void:
	if axis == "y":
		sheet.position.y = v
	else:
		sheet.position.x = v


func _pointer(ev: InputEvent) -> float:
	var p: Vector2 = ev.global_position if ev is InputEventMouse else ev.get("position")
	return p.y if axis == "y" else p.x


## Feed pointer events (InputEventMouseButton/Motion, ScreenTouch/Drag).
func handle(ev: InputEvent, now_ms: int = Time.get_ticks_msec()) -> void:
	var pressed_ev: bool = (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT) or ev is InputEventScreenTouch
	var motion_ev: bool = ev is InputEventMouseMotion or ev is InputEventScreenDrag
	if pressed_ev and ev.pressed:
		_dragging = true
		_moved = false
		_start_pointer = _pointer(ev)
		_start_value = _value()
		_last = _start_pointer
		_last_ms = now_ms
		_v = 0.0
	elif motion_ev and _dragging:
		var p := _pointer(ev)
		var dt := maxf((now_ms - _last_ms) / 1000.0, 0.008)
		_v = 0.8 * _v + 0.2 * (p - _last) / dt
		_last = p
		_last_ms = now_ms
		if absf(p - _start_pointer) > 4.0:
			_moved = true
		_set_value(Spring.rubber(_start_value + p - _start_pointer, detents.min(), detents.max()))
	elif pressed_ev and not ev.pressed and _dragging:
		_dragging = false
		release()


## Pick the detent (tap toggles between two) and spring there.
func release() -> void:
	var target := index
	if not _moved:
		target = (index + 1) % detents.size() if detents.size() > 1 else index
	else:
		var proj := _value() + _v * 0.18
		var best := INF
		for i in detents.size():
			var dist := absf(proj - detents[i])
			if dist < best:
				best = dist
				target = i
	go_to(target)


func go_to(i: int) -> void:
	index = clampi(i, 0, detents.size() - 1)
	var prop := "position:y" if axis == "y" else "position:x"
	if motion_enabled and sheet.is_inside_tree():
		var from := _value()
		var to: float = detents[index]
		var dur := Spring.settle_time()
		var tw := sheet.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_method(func(t: float) -> void:
			if is_instance_valid(sheet):
				_set_value(lerpf(from, to, Spring.progress(t))), 0.0, dur, dur)
	else:
		sheet.set_indexed(prop, detents[index])
	detent_changed.emit(index)

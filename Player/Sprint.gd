extends Node

@onready var controller: MovementController = get_parent()
var cam: Camera3D

@export var sprint_speed := 10.0         # Бег по дабл-тапу W
@export var exhausted_speed := 3.6       # Скорость, когда выдохся в ноль
@export var fov_multiplier := 1.07
@export var double_tap_window := 0.28    # Окно времени между двумя нажатиями W (сек)

@export_group("Stamina")
@export var max_stamina := 100.0
@export var drain_rate := 27.0           # Расход в секунду при спринте
@export var regen_rate := 20.0           # Восстановление в секунду
@export var min_stamina_to_recover := 25.0

var normal_speed: float = 5.2
var normal_fov := 75.0
var stamina: float = 100.0
var is_exhausted: bool = false

var _is_double_tap_sprinting: bool = false
var _last_w_tap_time: float = -10.0

var _stamina_bar: ProgressBar
var _stamina_canvas: CanvasLayer


func _ready() -> void:
	normal_speed = controller.speed
	stamina = max_stamina

	var cameras = get_parent().find_children("*", "Camera3D", true, false)
	if cameras.size() > 0:
		cam = cameras[0]
		normal_fov = cam.fov

	_create_stamina_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_W:
		var now := Time.get_ticks_msec() / 1000.0
		if now - _last_w_tap_time <= double_tap_window and not is_exhausted and not controller.is_crouching:
			_is_double_tap_sprinting = true
		_last_w_tap_time = now


func _create_stamina_ui() -> void:
	_stamina_canvas = CanvasLayer.new()
	add_child(_stamina_canvas)

	_stamina_bar = ProgressBar.new()
	_stamina_bar.max_value = max_stamina
	_stamina_bar.value = stamina
	_stamina_bar.show_percentage = false
	_stamina_bar.custom_minimum_size = Vector2(260, 8)
	_stamina_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_stamina_bar.offset_left = -130
	_stamina_bar.offset_right = 130
	_stamina_bar.offset_top = -38
	_stamina_bar.offset_bottom = -30
	_stamina_bar.modulate.a = 0.0
	_stamina_canvas.add_child(_stamina_bar)


func _physics_process(delta: float) -> void:
	if controller.is_knocked_out:
		_is_double_tap_sprinting = false
		_stamina_bar.modulate.a = 0.0
		return

	# Сбрасываем спринт, если игрок отпустил W, зажал Shift (скрытность) или выдохся
	if not Input.is_key_pressed(KEY_W) or controller.is_crouching or is_exhausted:
		_is_double_tap_sprinting = false

	var horiz_speed := Vector2(controller.velocity.x, controller.velocity.z).length()
	var sprinting := can_sprint() and horiz_speed > 1.0

	if sprinting:
		stamina = maxf(stamina - drain_rate * delta, 0.0)
		if stamina <= 0.0:
			is_exhausted = true
			_is_double_tap_sprinting = false
		controller.speed = sprint_speed
		if cam:
			cam.set_fov(lerp(cam.fov, normal_fov * fov_multiplier, delta * 8))
	else:
		var current_regen := regen_rate * (1.25 if horiz_speed < 0.8 else 0.75)
		stamina = minf(stamina + current_regen * delta, max_stamina)
		if is_exhausted and stamina >= min_stamina_to_recover:
			is_exhausted = false

		controller.speed = exhausted_speed if is_exhausted else normal_speed
		if cam:
			cam.set_fov(lerp(cam.fov, normal_fov, delta * 8))

	controller.set("is_exhausted", is_exhausted)

	_stamina_bar.value = stamina
	_stamina_bar.modulate = Color(1.0, 0.25, 0.25, _stamina_bar.modulate.a) if is_exhausted else Color(1.0, 1.0, 1.0, _stamina_bar.modulate.a)
	var target_alpha := 0.85 if (stamina < max_stamina - 0.5 or is_exhausted) else 0.0
	_stamina_bar.modulate.a = lerpf(_stamina_bar.modulate.a, target_alpha, 10.0 * delta)


func consume_stamina(amount: float) -> void:
	stamina = maxf(stamina - amount, 0.0)
	if stamina <= 0.0:
		is_exhausted = true
		_is_double_tap_sprinting = false


func can_sprint() -> bool:
	return (_is_double_tap_sprinting
			and not is_exhausted
			and not controller.is_crouching
			and controller.is_on_floor()
			and controller.input_axis.x >= 0.5)

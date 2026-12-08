extends CharacterBody3D
class_name MovementController

@export_group("CS / ULTRAKILL Physics")
@export var speed := 5.2                 # Спокойная обычная ходьба
@export var crouch_speed := 2.8          # Скорость крадучись на Shift (бесшумно)
@export var ground_accelerate := 16.0    # Резкость старта на земле
@export var ground_friction := 8.0       # Трение (остановка без скольжения)
@export var air_accelerate := 35.0       # Контроль в воздухе
@export var air_speed_cap := 2.0         # Лимит ускорения при стрейфах в прыжке
@export var jump_velocity := 8.5         # Прыжок
@export var gravity_force := 26.0        # Быстрая гравитация
@export var auto_bhop := false           # Выключена бесконечная распрыжка для хоррора

@export_group("Health & Fall Damage")
@export var max_hp := 100.0
@export var safe_fall_height := 3.8         # Безопасная высота падения (м)
@export var fall_damage_per_meter := 9.0    # Урон уменьшен на 50% (9 HP за каждый метр сверх нормы)
@export var speed_loss_per_lost_hp := 0.001 # -1% к скорости за каждые 10 потерянных HP
@export var min_hp_speed_multiplier := 0.75 # Нижний порог скорости при критическом HP (75%)

@export_group("Stealth & Sound Radius")
@export var walk_noise_radius := 11.0    # Слышимость обычной ходьбы (м)
@export var sprint_noise_radius := 38.0  # Слышимость бега/прыжка (почти вся карта)

@export_group("Stairs")
@export var max_step_height := 0.6
@export var floor_max_angle_deg := 50.0

const LEFT_HIDDEN := Vector3(-0.32, -0.65, -0.25)
const RIGHT_HIDDEN := Vector3(0.32, -0.65, -0.25)

var direction := Vector3.ZERO
var input_axis := Vector2.ZERO
var _step_cooldown := 0.0

var _step_params := PhysicsTestMotionParameters3D.new()
var _step_result := PhysicsTestMotionResult3D.new()
var hp: float = 100.0
var is_knocked_out: bool = false
var is_crouching: bool = false
var is_exhausted: bool = false
var current_noise_radius: float = 0.0
var voice_noise_radius: float = 0.0

var left_arm: MeshInstance3D
var right_arm: MeshInstance3D
var _wall_push_cd: float = 0.0
var _jump_noise_timer: float = 0.0
var _head_node: Node3D
var _default_head_y: float = 1.6
var _sprint_node: Node

# Переменные для отслеживания падения
var _was_on_floor: bool = true
var _fall_peak_y: float = 0.0

# UI экрана (кровавая рамка + экран нокаута)
var red_screen: ColorRect
var blood_vignette: TextureRect
var _damage_flash: float = 0.0

func _ready() -> void:
	floor_max_angle = deg_to_rad(floor_max_angle_deg)
	hp = max_hp
	_fall_peak_y = global_position.y
	_head_node = get_node_or_null("Head")
	_sprint_node = get_node_or_null("Sprint")
	if _head_node:
		_default_head_y = _head_node.position.y
	
	var canvas = CanvasLayer.new()
	add_child(canvas)

	# 1. Процедурная кровавая рамка по краям экрана
	blood_vignette = TextureRect.new()
	blood_vignette.texture = _create_blood_vignette_texture()
	blood_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	blood_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	blood_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blood_vignette.modulate = Color(1.0, 1.0, 1.0, 0.0)
	canvas.add_child(blood_vignette)

	# 2. Общий красный оверлей (для вспышки урона и нокаута)
	red_screen = ColorRect.new()
	red_screen.color = Color(0.75, 0.0, 0.0, 0.0)
	red_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	red_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(red_screen)

	# 3. Надпись для рестарта при смерти/нокауте
	var restart_label = Label.new()
	restart_label.name = "RestartLabel"
	restart_label.text = "Нажми ПРОБЕЛ для рестарта"
	restart_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	restart_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	restart_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	restart_label.add_theme_font_size_override("font_size", 32)
	restart_label.visible = false
	canvas.add_child(restart_label)

	left_arm = find_child("LeftArm", true, false) as MeshInstance3D
	right_arm = find_child("RightArm", true, false) as MeshInstance3D
	if left_arm:
		left_arm.position = LEFT_HIDDEN
	if right_arm:
		right_arm.position = RIGHT_HIDDEN


func get_hp_speed_multiplier() -> float:
	var lost_hp := maxf(max_hp - hp, 0.0)
	var mult := 1.0 - (lost_hp * speed_loss_per_lost_hp)
	if hp < 25.0:
		mult -= 0.12 # Дополнительная лёгкая хромота на грани смерти
	return clampf(mult, min_hp_speed_multiplier, 1.0)


func _create_blood_vignette_texture() -> ImageTexture:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size * 0.5, size * 0.5)
	for y in range(size):
		for x in range(size):
			var nx := absf(float(x) - center.x) / center.x
			var ny := absf(float(y) - center.y) / center.y
			var edge_dist := maxf(nx, ny)
			var alpha := clampf((edge_dist - 0.52) / 0.48, 0.0, 1.0)
			alpha = alpha * alpha * 0.92
			img.set_pixel(x, y, Color(0.65, 0.0, 0.02, alpha))
	return ImageTexture.create_from_image(img)


func _physics_process(delta: float) -> void:
	_update_blood_ui(delta)

	if is_knocked_out:
		current_noise_radius = 0.0
		if Input.is_action_just_pressed(&"jump"):
			get_tree().reload_current_scene()
			return
		if not is_on_floor():
			velocity.y -= (gravity_force * 0.7) * delta
		else:
			velocity.x = move_toward(velocity.x, 0, 3.0 * delta)
			velocity.z = move_toward(velocity.z, 0, 3.0 * delta)
		move_and_slide()
		return

	input_axis = Input.get_vector(&"move_back", &"move_forward",
			&"move_left", &"move_right")
	
	# Зажатый Shift = тихо и медленно красться
	is_crouching = Input.is_key_pressed(KEY_SHIFT) or Input.is_action_pressed(&"sprint")
	if _head_node:
		var target_y := _default_head_y * 0.65 if is_crouching else _default_head_y
		_head_node.position.y = lerpf(_head_node.position.y, target_y, 12.0 * delta)

	var aim: Basis = get_global_transform().basis
	direction = (aim.z * -input_axis.x + aim.x * input_axis.y).normalized()
	_wall_push_cd = maxf(_wall_push_cd - delta, 0.0)
	_jump_noise_timer = maxf(_jump_noise_timer - delta, 0.0)

	if Input.is_action_just_pressed(&"jump") and _wall_push_cd <= 0.0 and not is_exhausted:
		if _try_wall_push():
			if _sprint_node and _sprint_node.has_method("consume_stamina"):
				_sprint_node.consume_stamina(16.0)
			_jump_noise_timer = 0.45
			_update_noise_level()
			move_and_slide()
			_check_fall_damage()
			return

	var wants_jump := (Input.is_action_pressed(&"jump") if auto_bhop else Input.is_action_just_pressed(&"jump")) and not is_exhausted
	
	if is_on_floor():
		if wants_jump:
			velocity.y = jump_velocity
			if _sprint_node and _sprint_node.has_method("consume_stamina"):
				_sprint_node.consume_stamina(15.0)
			_jump_noise_timer = 0.45
			_air_move(delta)
		else:
			_ground_move(delta)
	else:
		velocity.y -= gravity_force * delta
		_air_move(delta)
	
	if is_on_floor() and direction.length_squared() > 0.01:
		handle_stairs(delta)
	
	move_and_slide()
	_check_fall_damage()
	_update_noise_level()


func _check_fall_damage() -> void:
	if not is_on_floor():
		if _was_on_floor:
			_fall_peak_y = global_position.y
		elif global_position.y > _fall_peak_y:
			_fall_peak_y = global_position.y
	else:
		if not _was_on_floor:
			var fall_distance := _fall_peak_y - global_position.y
			if fall_distance > safe_fall_height:
				var dmg := (fall_distance - safe_fall_height) * fall_damage_per_meter
				take_damage(dmg, global_position + Vector3.DOWN)
		_fall_peak_y = global_position.y

	_was_on_floor = is_on_floor()


func take_damage(amount: float, source_pos: Vector3 = Vector3.ZERO) -> void:
	if is_knocked_out or amount <= 0.0:
		return

	hp = maxf(hp - amount, 0.0)
	_damage_flash = 0.45
	_jump_noise_timer = 0.6

	if _head_node and hp > 0.0:
		var shake := create_tween()
		shake.tween_property(_head_node, "position:y", _default_head_y * 0.55, 0.08)
		shake.tween_property(_head_node, "position:y", _default_head_y, 0.2)

	if hp <= 0.0:
		get_knocked_out(source_pos if source_pos != Vector3.ZERO else global_position)


func _update_blood_ui(delta: float) -> void:
	if not blood_vignette:
		return

	var missing_ratio := clampf(1.0 - (hp / maxf(max_hp, 1.0)), 0.0, 1.0)
	var target_alpha := missing_ratio

	if hp > 0.0 and hp < max_hp * 0.35:
		var pulse := (sin(Time.get_ticks_msec() * 0.008) + 1.0) * 0.5
		target_alpha = clampf(target_alpha + pulse * 0.22, 0.0, 1.0)

	blood_vignette.modulate.a = lerpf(blood_vignette.modulate.a, target_alpha, 8.0 * delta)

	if not is_knocked_out and red_screen:
		_damage_flash = move_toward(_damage_flash, 0.0, 1.6 * delta)
		red_screen.color.a = _damage_flash


func _update_noise_level() -> void:
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var move_noise := 0.0

	if _jump_noise_timer > 0.0 or not is_on_floor():
		move_noise = sprint_noise_radius
	elif is_crouching or horiz_speed < 0.8:
		move_noise = 0.0
	elif horiz_speed > 7.8 * get_hp_speed_multiplier():
		move_noise = sprint_noise_radius
	else:
		move_noise = walk_noise_radius

	current_noise_radius = maxf(move_noise, voice_noise_radius)


func _ground_move(delta: float) -> void:
	var current_speed := Vector2(velocity.x, velocity.z).length()
	if current_speed > 0.0:
		var drop := current_speed * ground_friction * delta
		var new_speed := maxf(current_speed - drop, 0.0) / current_speed
		velocity.x *= new_speed
		velocity.z *= new_speed
	
	# Учитываем штраф за потерянное HP (-1% за каждые 10 потерянных HP)
	var hp_mult := get_hp_speed_multiplier()
	var target_speed := (crouch_speed * hp_mult) if is_crouching else speed
	_accelerate_quake(direction, target_speed, ground_accelerate, delta)


func _air_move(delta: float) -> void:
	_accelerate_quake(direction, air_speed_cap, air_accelerate, delta)


func _accelerate_quake(wish_dir: Vector3, wish_speed: float, accel: float, delta: float) -> void:
	var current_speed := velocity.dot(wish_dir)
	var add_speed := wish_speed - current_speed
	if add_speed <= 0.0:
		return
	
	var accel_speed := accel * wish_speed * delta
	if accel_speed > add_speed:
		accel_speed = add_speed
	
	velocity.x += accel_speed * wish_dir.x
	velocity.z += accel_speed * wish_dir.z


func handle_stairs(delta: float) -> void:
	var horizontal_motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if horizontal_motion.length_squared() < 0.0001:
		return
	
	if not test_move(global_transform, horizontal_motion):
		return
	
	var step_up_transform := global_transform
	var step_up_vector := Vector3.UP * max_step_height
	if test_move(step_up_transform, step_up_vector):
		return
	step_up_transform.origin += step_up_vector
	
	var forward_dist := maxf(horizontal_motion.length(), 0.08)
	var forward_step := horizontal_motion.normalized() * forward_dist
	if test_move(step_up_transform, forward_step):
		return
	step_up_transform.origin += forward_step
	
	_step_params.from = step_up_transform
	_step_params.motion = Vector3.DOWN * max_step_height
	
	if PhysicsServer3D.body_test_motion(get_rid(), _step_params, _step_result):
		if _step_result.get_collision_normal().angle_to(Vector3.UP) <= floor_max_angle:
			var step_height := max_step_height - _step_result.get_travel().length()
			if step_height > 0.01 and step_height <= max_step_height:
				var saved_vel := velocity
				global_position.y += step_height
				velocity = saved_vel


func get_knocked_out(enemy_pos: Vector3) -> void:
	if is_knocked_out:
		return
	is_knocked_out = true
	hp = 0.0
	
	var push_dir = (global_position - enemy_pos).normalized()
	push_dir.y = 0
	if push_dir.length_squared() < 0.01:
		push_dir = global_transform.basis.z
	velocity = push_dir * 45.0 + Vector3.UP * 15.0
	
	var head = get_node_or_null("Head")
	var tween = create_tween().set_parallel(true)
	
	if head:
		head.set_process_unhandled_input(false)
		tween.tween_property(head, "position:y", 0.3, 0.4).set_trans(Tween.TRANS_BOUNCE)
		tween.tween_property(head, "rotation_degrees:z", 70.0, 0.35).set_trans(Tween.TRANS_CUBIC)
		tween.tween_property(head, "rotation_degrees:x", 25.0, 0.35)
	
	tween.tween_property(red_screen, "color:a", 0.65, 2.0)
	var restart_label = red_screen.get_parent().get_node_or_null("RestartLabel")
	if restart_label:
		restart_label.visible = true


func _try_wall_push() -> bool:
	var space := get_world_3d().direct_space_state
	var aim := global_transform.basis
	var forward := -aim.z
	var right := aim.x
	var origin := global_position + Vector3.UP * 1.1
	var reach := 1.15

	var q_left := PhysicsRayQueryParameters3D.create(origin - right * 0.25, origin - right * 0.45 + forward * reach)
	var q_center := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach)
	var q_right := PhysicsRayQueryParameters3D.create(origin + right * 0.25, origin + right * 0.45 + forward * reach)
	q_left.exclude = [self]
	q_center.exclude = [self]
	q_right.exclude = [self]

	var hit_left := not space.intersect_ray(q_left).is_empty()
	var hit_center := not space.intersect_ray(q_center).is_empty()
	var hit_right := not space.intersect_ray(q_right).is_empty()

	if not hit_left and not hit_center and not hit_right:
		return false

	_wall_push_cd = 0.35
	var push_vec := Vector3.ZERO

	if hit_left and not hit_right and not hit_center:
		_animate_arm(left_arm, LEFT_HIDDEN, Vector3(-0.22, -0.14, -0.62))
		push_vec = (right * 0.85 + forward * 0.65).normalized() * 11.0
	elif hit_right and not hit_left and not hit_center:
		_animate_arm(right_arm, RIGHT_HIDDEN, Vector3(0.22, -0.14, -0.62))
		push_vec = (-right * 0.85 + forward * 0.65).normalized() * 11.0
	else:
		_animate_arm(left_arm, LEFT_HIDDEN, Vector3(-0.18, -0.14, -0.62))
		_animate_arm(right_arm, RIGHT_HIDDEN, Vector3(0.18, -0.14, -0.62))
		push_vec = -forward * 10.5

	velocity.x = push_vec.x
	velocity.z = push_vec.z
	if is_on_floor():
		velocity.y = 4.2
	return true


func _animate_arm(arm: MeshInstance3D, rest_pos: Vector3, push_pos: Vector3) -> void:
	if not arm:
		return
	var tween := create_tween()
	tween.tween_property(arm, "position", push_pos, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(arm, "rotation_degrees:x", -15.0, 0.08)
	tween.tween_property(arm, "position", rest_pos, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.parallel().tween_property(arm, "rotation_degrees:x", 0.0, 0.22)

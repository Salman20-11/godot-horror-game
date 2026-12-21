extends Node3D

@export var mouse_sensitivity: float = 0.002

@export_group("Раскачка и инерция камеры")
@export var walk_bob_freq: float = 2.1        # Частота шагов
@export var walk_bob_amp: float = 0.06        # Амплитуда качания вверх-вниз
@export var step_roll_deg: float = 1.4        # Раскачка горизонта в такт шагам (градусы)
@export var strafe_tilt_deg: float = 2.4      # Наклон при движении боком (A/D)
@export var mouse_sway_amount: float = 0.035  # Завал камеры при резком повороте мыши
@export var mouse_smoothness: float = 22.0
@export var normal_fov: float = 75.0
@export var sprint_fov: float = 85.0

@export_group("Дрожь от близости монстра")
@export var terror_distance: float = 12.0     # С какого расстояния (м) начинает трясти камеру
@export var max_shake_amp: float = 0.035      # Сила дрожи вплотную к монстру

@export_group("Адаптация зрения в темноте")
@export var min_brightness: float = 0.15
@export var max_brightness: float = 0.85
@export var light_radius: float = 9.0
@export var sense_distance: float = 5.0

var eye_light: OmniLight3D = null
var cam: Camera3D = null
var player_body: CharacterBody3D = null
var stalker: Node3D = null

var base_cam_pos: Vector3 = Vector3.ZERO
var target_rot_x: float = 0.0
var target_body_rot_y: float = 0.0
var bob_timer: float = 0.0
var mouse_sway_roll: float = 0.0

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	player_body = get_parent() as CharacterBody3D
	if player_body:
		target_body_rot_y = player_body.rotation.y
	target_rot_x = rotation.x
	
	stalker = get_tree().current_scene.find_child("Stalker", true, false)
	cam = get_viewport().get_camera_3d()
	
	if cam:
		base_cam_pos = cam.position
		cam.fov = normal_fov
		
		var old_flashlight = cam.get_node_or_null("Flashlight")
		if old_flashlight:
			old_flashlight.queue_free()
			
		eye_light = OmniLight3D.new()
		eye_light.name = "EyeAdaptationLight"
		eye_light.light_color = Color(0.75, 0.82, 0.95)
		eye_light.light_energy = min_brightness
		eye_light.omni_range = light_radius
		eye_light.omni_attenuation = 1.6
		eye_light.shadow_enabled = false
		cam.add_child(eye_light)

func _process(delta: float) -> void:
	if not cam:
		return

	# 1. Плавный поворот головы
	rotation.x = lerp_angle(rotation.x, target_rot_x, delta * mouse_smoothness)
	if player_body:
		player_body.rotation.y = lerp_angle(player_body.rotation.y, target_body_rot_y, delta * mouse_smoothness)

	# 2. Раскачка при шагах, стрейфах и резких поворотах мыши
	var target_fov = normal_fov
	var total_roll = 0.0
	var target_pos = base_cam_pos
	
	if player_body:
		var horiz_speed = Vector2(player_body.velocity.x, player_body.velocity.z).length()
		var is_sprinting = horiz_speed > 7.5
		
		# Наклон при стрейфах (A / D)
		var strafe_input = 0.0
		if Input.is_key_pressed(KEY_A):
			strafe_input -= 1.0
		if Input.is_key_pressed(KEY_D):
			strafe_input += 1.0
		total_roll += deg_to_rad(-strafe_input * strafe_tilt_deg)
		
		if player_body.is_on_floor() and horiz_speed > 0.5:
			var speed_mult = 1.35 if is_sprinting else 1.0
			bob_timer += delta * horiz_speed * walk_bob_freq
			
			# Качание позиции (восьмёрка: влево-вправо + вверх-вниз)
			var bob_offset = Vector3(
				cos(bob_timer * 0.5) * walk_bob_amp * 0.75 * speed_mult,
				sin(bob_timer) * walk_bob_amp * speed_mult,
				0.0
			)
			target_pos = base_cam_pos + bob_offset
			
			# Раскачка горизонта в такт шагам
			total_roll += deg_to_rad(cos(bob_timer * 0.5) * step_roll_deg * speed_mult)
			
			if is_sprinting:
				target_fov = sprint_fov
		else:
			# Медленное дыхание в покое
			bob_timer += delta * 1.6
			target_pos = base_cam_pos + Vector3(0.0, sin(bob_timer) * 0.014, 0.0)
			total_roll += deg_to_rad(sin(bob_timer * 0.5) * 0.35)

	# Затухающая раскачка от поворота мыши
	mouse_sway_roll = lerp(mouse_sway_roll, 0.0, delta * 10.0)
	total_roll += mouse_sway_roll

	# 3. Паническая дрожь камеры, если Stalker близко
	var shake_offset = Vector3.ZERO
	if not stalker:
		stalker = get_tree().current_scene.find_child("Stalker", true, false)
	if stalker and player_body:
		var dist_to_monster = player_body.global_position.distance_to(stalker.global_position)
		if dist_to_monster < terror_distance:
			var panic = clamp(1.0 - (dist_to_monster / terror_distance), 0.0, 1.0)
			var strength = panic * panic * max_shake_amp
			shake_offset = Vector3(
				randf_range(-strength, strength),
				randf_range(-strength, strength),
				0.0
			)
			# Лёгкий эффект туннельного зрения от страха
			target_fov -= panic * 6.0

	cam.position = cam.position.lerp(target_pos, delta * 14.0) + shake_offset
	cam.rotation.z = lerp_angle(cam.rotation.z, total_roll, delta * 12.0)
	cam.fov = lerp(cam.fov, target_fov, delta * 8.0)

	# 4. Адаптация зрения к темноте при приближении к стенам
	if eye_light:
		var space = get_world_3d().direct_space_state
		var from = cam.global_position
		var to = from - cam.global_transform.basis.z * sense_distance
		var query = PhysicsRayQueryParameters3D.create(from, to)
		if player_body:
			query.exclude = [player_body.get_rid()]
			
		var hit = space.intersect_ray(query)
		var target_energy = min_brightness
		if not hit.is_empty():
			var dist = from.distance_to(hit["position"])
			var factor = clamp(dist / sense_distance, 0.0, 1.0)
			target_energy = lerp(max_brightness, min_brightness, factor)
		
		eye_light.light_energy = lerp(eye_light.light_energy, target_energy, delta * 4.0)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		target_body_rot_y -= event.relative.x * mouse_sensitivity
		target_rot_x -= event.relative.y * mouse_sensitivity
		target_rot_x = clamp(target_rot_x, deg_to_rad(-85.0), deg_to_rad(85.0))
		
		# Добавляем лёгкий завал камеры в сторону поворота мыши
		mouse_sway_roll = clamp(mouse_sway_roll - event.relative.x * mouse_sway_amount * 0.02, deg_to_rad(-4.5), deg_to_rad(4.5))

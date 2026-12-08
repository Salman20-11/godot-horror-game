extends CharacterBody3D

enum State { INVESTIGATE, SEARCH, PATROL }

@export_group("Movement")
@export var patrol_speed: float = 4.5
@export var search_speed: float = 6.5
@export var chase_speed: float = 12.5
@export var acceleration: float = 20.0
@export var rotation_speed: float = 8.0
@export var gravity: float = 14.0
@export var stair_jump_force: float = 10.5

@export_group("Animation")
@export var anim_base_speed: float = 9.5

@export_group("Stairs")
@export var max_step_height: float = 0.6
@export var floor_max_angle_deg: float = 50.0
@export var prediction_time: float = 0.75

@export_group("Blind Hearing AI")
@export var catch_distance: float = 1.7
@export var breathing_radius: float = 4.5
@export var patrol_radius: float = 22.0
@export var search_radius: float = 6.5
@export var search_checks: int = 3

@export_group("Audio Files")
@export var step_sound: AudioStream
@export var alert_sound: AudioStream
@export var heartbeat_sound: AudioStream
@export var ambient_sound: AudioStream
@export var footstep_max_distance: float = 38.0
@export var heartbeat_max_distance: float = 16.0

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D

var player: CharacterBody3D = null
var anim_player: AnimationPlayer = null
var move_anim_name: String = ""
var idle_anim_name: String = ""

var current_state: State = State.PATROL
var last_heard_pos: Vector3 = Vector3.ZERO
var path_timer: float = 0.0
var _search_points_left: int = 0
var _search_pause_timer: float = 0.0

var _step_params := PhysicsTestMotionParameters3D.new()
var _step_result := PhysicsTestMotionResult3D.new()

var _step_player_3d: AudioStreamPlayer3D
var _alert_player_3d: AudioStreamPlayer3D
var _heartbeat_player: AudioStreamPlayer
var _ambient_player: AudioStreamPlayer
var _step_timer: float = 0.0
var _heart_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	floor_max_angle = deg_to_rad(floor_max_angle_deg)
	player = get_tree().root.find_child("Player", true, false)
	anim_player = find_child("AnimationPlayer", true, false)
	if anim_player:
		var anim_list = anim_player.get_animation_list()
		if anim_list.size() >= 3:
			idle_anim_name = anim_list[0]
			move_anim_name = anim_list[2]
			anim_player.get_animation(idle_anim_name).loop_mode = Animation.LOOP_LINEAR
			anim_player.get_animation(move_anim_name).loop_mode = Animation.LOOP_LINEAR
			anim_player.play(move_anim_name)
		elif anim_list.size() > 0:
			move_anim_name = anim_list[0]
			anim_player.get_animation(move_anim_name).loop_mode = Animation.LOOP_LINEAR
			anim_player.play(move_anim_name)

	_setup_audio_players()
	_pick_new_patrol_target()

func _setup_audio_players() -> void:
	_step_player_3d = AudioStreamPlayer3D.new()
	_step_player_3d.stream = step_sound
	_step_player_3d.max_distance = footstep_max_distance
	_step_player_3d.unit_size = 5.0
	_step_player_3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(_step_player_3d)

	_alert_player_3d = AudioStreamPlayer3D.new()
	_alert_player_3d.stream = alert_sound
	_alert_player_3d.max_distance = 45.0
	_alert_player_3d.unit_size = 7.0
	add_child(_alert_player_3d)

	_heartbeat_player = AudioStreamPlayer.new()
	_heartbeat_player.stream = heartbeat_sound
	_heartbeat_player.volume_db = -6.0
	add_child(_heartbeat_player)

	_ambient_player = AudioStreamPlayer.new()
	_ambient_player.stream = ambient_sound
	_ambient_player.volume_db = -12.0
	add_child(_ambient_player)
	if ambient_sound:
		_ambient_player.play()

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

	path_timer -= delta

	if player and player.get("is_knocked_out"):
		if current_state != State.PATROL:
			current_state = State.PATROL
			_pick_new_patrol_target()

	if player and not player.get("is_knocked_out"):
		if _can_catch_player():
			player.get_knocked_out(global_position)
			current_state = State.PATROL
			_pick_new_patrol_target()
			return

	_check_hearing()

	match current_state:
		State.INVESTIGATE:
			if path_timer <= 0.0:
				var nav_map := get_world_3d().navigation_map
				nav_agent.target_position = NavigationServer3D.map_get_closest_point(nav_map, last_heard_pos)
				path_timer = 0.15

			_move_along_path(chase_speed, delta)

			if nav_agent.is_navigation_finished() or global_position.distance_to(last_heard_pos) < 1.6:
				current_state = State.SEARCH
				_search_points_left = search_checks
				_search_pause_timer = 0.4
				_pick_search_point()

		State.SEARCH:
			if _search_pause_timer > 0.0:
				_search_pause_timer -= delta
				velocity.x = move_toward(velocity.x, 0.0, acceleration * delta)
				velocity.z = move_toward(velocity.z, 0.0, acceleration * delta)
				rotation.y += sin(Time.get_ticks_msec() * 0.008) * 3.0 * delta
			else:
				_move_along_path(search_speed, delta)
				if nav_agent.is_navigation_finished():
					_search_points_left -= 1
					if _search_points_left > 0:
						_search_pause_timer = 0.6
						_pick_search_point()
					else:
						current_state = State.PATROL
						_pick_new_patrol_target()

		State.PATROL:
			if nav_agent.is_navigation_finished():
				_pick_new_patrol_target()
			_move_along_path(patrol_speed, delta)

	if is_on_floor():
		handle_stairs(delta)

	move_and_slide()
	_sync_animation_to_speed()
	_update_audio(delta)

func _update_audio(delta: float) -> void:
	var horiz_speed := Vector2(velocity.x, velocity.z).length()

	if step_sound and is_on_floor() and horiz_speed > 0.8:
		var step_interval := clampf(2.7 / horiz_speed, 0.22, 0.68)
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = step_interval
			_step_player_3d.pitch_scale = _rng.randf_range(0.88, 1.08) if horiz_speed < 8.0 else _rng.randf_range(1.05, 1.2)
			_step_player_3d.volume_db = -3.0 if horiz_speed < 8.0 else 3.0
			_step_player_3d.play()
	else:
		_step_timer = 0.08

	if heartbeat_sound and player and not player.get("is_knocked_out"):
		var dist := global_position.distance_to(player.global_position)
		if dist < heartbeat_max_distance:
			var panic := clampf(1.0 - (dist / heartbeat_max_distance), 0.0, 1.0)
			var beat_interval := lerpf(1.05, 0.36, panic)
			_heart_timer -= delta
			if _heart_timer <= 0.0:
				_heart_timer = beat_interval
				_heartbeat_player.volume_db = lerpf(-16.0, 2.0, panic)
				_heartbeat_player.pitch_scale = lerpf(0.95, 1.22, panic)
				_heartbeat_player.play()
		else:
			_heart_timer = 0.2

func _sync_animation_to_speed() -> void:
	if not anim_player or move_anim_name.is_empty():
		return

	var horiz_speed := Vector2(velocity.x, velocity.z).length()

	if horiz_speed < 0.25:
		if not idle_anim_name.is_empty() and idle_anim_name != move_anim_name:
			if anim_player.current_animation != idle_anim_name:
				anim_player.play(idle_anim_name, 0.2)
			anim_player.speed_scale = 1.0
		else:
			anim_player.speed_scale = 0.0
	else:
		if anim_player.current_animation != move_anim_name:
			anim_player.play(move_anim_name, 0.15)
		anim_player.speed_scale = clampf(horiz_speed / maxf(anim_base_speed, 0.1), 0.2, 2.5)

func _can_catch_player() -> bool:
	var y_diff := absf(player.global_position.y - global_position.y)
	if y_diff > 1.5:
		return false

	if global_position.distance_to(player.global_position) >= catch_distance:
		return false

	return _has_clear_line_to_player()

func _has_clear_line_to_player() -> bool:
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3.UP * 1.0
	var to := player.global_position + Vector3.UP * 1.0
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [self, player]
	return space.intersect_ray(query).is_empty()

func _check_hearing() -> void:
	if not player or player.get("is_knocked_out"):
		return

	var noise_radius: float = player.get("current_noise_radius")
	var dist := global_position.distance_to(player.global_position)
	var y_diff := absf(player.global_position.y - global_position.y)

	var player_horiz_speed := Vector2(player.velocity.x, player.velocity.z).length()
	var is_crouching := bool(player.get("is_crouching"))
	var is_frozen_crouch := is_crouching and player_horiz_speed < 0.15

	var heard_close_movement := (
		not is_frozen_crouch
		and player_horiz_speed >= 0.15
		and y_diff <= 1.6
		and dist <= breathing_radius
		and _has_clear_line_to_player()
	)

	var effective_radius := noise_radius * 0.5 if y_diff > 2.2 else noise_radius
	var heard_steps := (noise_radius > 0.0 and dist <= effective_radius)

	if heard_close_movement or heard_steps:
		var player_vel := Vector3(player.velocity.x, 0.0, player.velocity.z)
		var pred := 0.0 if (y_diff > 2.2 or heard_close_movement) else prediction_time
		last_heard_pos = player.global_position + player_vel * pred
		if current_state != State.INVESTIGATE:
			if current_state == State.PATROL and alert_sound and _alert_player_3d and not _alert_player_3d.playing:
				_alert_player_3d.pitch_scale = _rng.randf_range(0.92, 1.08)
				_alert_player_3d.play()
			current_state = State.INVESTIGATE
			path_timer = 0.0

func _pick_search_point() -> void:
	var nav_map := get_world_3d().navigation_map
	var random_offset := Vector3(
		randf_range(-search_radius, search_radius),
		0.0,
		randf_range(-search_radius, search_radius)
	)
	var candidate := last_heard_pos + random_offset
	nav_agent.target_position = NavigationServer3D.map_get_closest_point(nav_map, candidate)

func _move_along_path(target_speed: float, delta: float) -> void:
	var next_pos: Vector3
	var force_jump: bool = false

	var same_floor := absf(last_heard_pos.y - global_position.y) < 1.6
	if current_state == State.INVESTIGATE and same_floor and _has_low_obstacle_towards_target():
		next_pos = last_heard_pos
		force_jump = true
	elif nav_agent.is_navigation_finished():
		velocity.x = move_toward(velocity.x, 0.0, acceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, acceleration * delta)
		return
	else:
		next_pos = nav_agent.get_next_path_position()

	var dir := next_pos - global_position
	var height_diff := dir.y
	dir.y = 0.0

	if dir.length_squared() > 0.001:
		dir = dir.normalized()
		velocity.x = lerp(velocity.x, dir.x * target_speed, acceleration * delta)
		velocity.z = lerp(velocity.z, dir.z * target_speed, acceleration * delta)

		var target_angle := atan2(dir.x, dir.z)
		rotation.y = lerp_angle(rotation.y, target_angle, rotation_speed * delta)

	if is_on_floor() and (force_jump or height_diff > 1.2):
		velocity.y = stair_jump_force

func _has_low_obstacle_towards_target() -> bool:
	var to_target := last_heard_pos - global_position
	var horizontal_dist := Vector2(to_target.x, to_target.z).length()
	
	if horizontal_dist > 12.0 or to_target.y < -0.5:
		return false

	var dir := Vector3(to_target.x, 0.0, to_target.z).normalized()
	var space_state := get_world_3d().direct_space_state

	var low_from := global_position + Vector3.UP * 0.65
	var low_query := PhysicsRayQueryParameters3D.create(low_from, low_from + dir * 1.6)
	low_query.exclude = [self, player]
	if space_state.intersect_ray(low_query).is_empty():
		return false

	var high_from := global_position + Vector3.UP * 1.8
	var high_query := PhysicsRayQueryParameters3D.create(high_from, high_from + dir * 1.6)
	high_query.exclude = [self, player]
	return space_state.intersect_ray(high_query).is_empty()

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

func _pick_new_patrol_target() -> void:
	var nav_map := get_world_3d().navigation_map
	var random_offset := Vector3(
		randf_range(-patrol_radius, patrol_radius),
		0.0,
		randf_range(-patrol_radius, patrol_radius)
	)
	var candidate := global_position + random_offset
	nav_agent.target_position = NavigationServer3D.map_get_closest_point(nav_map, candidate)

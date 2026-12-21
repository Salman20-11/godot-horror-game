extends CharacterBody3D

enum State { INVESTIGATE, SEARCH, STARE_DOWN, KILL_APPROACH, PATROL }

const STEP_BUS_NAME := "MonsterSteps"
const FOOTSTEP_RES_PATHS: Array[String] = [
	"res://monster_step.wav",
	"res://monster_step.ogg",
	"res://monster_step.mp3"
]

@export_group("Movement")
@export var patrol_speed: float = 4.2
@export var search_speed: float = 3.1
@export var stare_approach_speed: float = 2.6
@export var chase_speed: float = 13.0
@export var acceleration: float = 22.0
@export var rotation_speed: float = 8.0
@export var gravity: float = 14.0
@export var stair_jump_force: float = 10.5

@export_group("5-Second Stalk & Max-Speed Kill")
@export var kill_approach_trigger_dist: float = 10.0
@export var kill_stalk_duration: float = 5.0
@export var kill_stalk_speed: float = 2.2
@export var kill_max_chase_speed: float = 18.0
@export var kill_lost_sight_grace: float = 4.0

@export_group("Procedural 4-Legged Monster")
@export var body_height: float = 1.25
@export var leg_upper_len: float = 1.15
@export var leg_lower_len: float = 1.25
@export var max_chase_leg_stretch: float = 2.15
@export var step_trigger_dist: float = 1.05
@export var step_duration: float = 0.24
@export var creepy_erratic_twitch: float = 1.35

@export_group("Creepy Head Lock & Stare Down")
@export var head_turn_speed: float = 18.0
@export var max_head_yaw_deg: float = 135.0
@export var stare_chance: float = 0.30
@export var stare_duration: float = 5.0
@export var stare_stand_distance: float = 2.35
@export var stare_max_trigger_dist: float = 14.0
@export var stare_cooldown: float = 25.0

@export_group("Stairs")
@export var max_step_height: float = 0.6
@export var floor_max_angle_deg: float = 50.0
@export var prediction_time: float = 0.75

@export_group("Blind Hearing & Freeze Tension")
@export var catch_distance: float = 1.75
@export var room_tension_radius: float = 8.5
@export var patrol_radius: float = 22.0
@export var search_radius: float = 5.5
@export var search_checks: int = 4

@export_group("Side Threat Indicators")
@export var threat_detect_distance: float = 18.0

@export_group("Audio & Footsteps")
@export var footstep_sound: AudioStream = null
@export var footstep_max_distance: float = 40.0
@export var footstep_unit_size: float = 5.5
@export var wall_muffle_cutoff_hz: float = 480.0
@export var wall_muffle_volume_db: float = -8.0
@export var heartbeat_max_distance: float = 18.0

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D

var player: CharacterBody3D = null
var sprint_node: Node = null

var current_state: State = State.PATROL
var last_heard_pos: Vector3 = Vector3.ZERO
var path_timer: float = 0.0
var _search_points_left: int = 0
var _search_pause_timer: float = 0.0

var _stare_timer: float = 0.0
var _stare_cooldown_timer: float = 0.0
var _stare_approach_timer: float = 0.0
var _stare_arrived: bool = false

var _kill_stalk_timer: float = 0.0
var _kill_hard_chase: bool = false
var _kill_lost_sight_timer: float = 0.0

var _step_params := PhysicsTestMotionParameters3D.new()
var _step_result := PhysicsTestMotionResult3D.new()

# Узлы процедурного монстра
var _monster_root: Node3D
var _torso_node: Node3D
var _neck_node: Node3D
var _head_node: Node3D
var _jaw_node: Node3D
var _left_arm_node: Node3D
var _right_arm_node: Node3D
var _legs: Array[Dictionary] = []
var _leg_step_lock_timer: float = 0.0
var _leg_stretch: float = 1.0
var _limp_phase: float = 0.0

# Аудио
var _step_player_3d: AudioStreamPlayer3D
var _heartbeat_player: AudioStreamPlayer
var _ambient_player: AudioStreamPlayer

var _step_bus_idx: int = -1
var _step_lowpass: AudioEffectLowPassFilter = null
var _current_cutoff_hz: float = 18000.0
var _current_bus_db: float = 0.0
var _step_sound_cooldown: float = 0.0

var _heart_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _left_signal: TextureRect
var _right_signal: TextureRect


func _ready() -> void:
	_rng.randomize()
	floor_max_angle = deg_to_rad(floor_max_angle_deg)
	floor_snap_length = 0.6
	floor_stop_on_slope = false

	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col:
		col.position = Vector3(0.0, 0.95, 0.0)
		col.rotation = Vector3.ZERO

	player = get_tree().root.find_child("Player", true, false)
	if player:
		sprint_node = player.get_node_or_null("Sprint")

	var old_model := get_node_or_null("Sketchfab_Scene") as Node3D
	if old_model:
		old_model.visible = false

	_build_procedural_monster()
	_setup_step_audio_bus()
	_setup_procedural_audio()
	_setup_side_threat_ui()
	_pick_new_patrol_target()


func _add_part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	inst.rotation_degrees = rot_deg
	inst.scale = scl
	parent.add_child(inst)
	return inst


func _build_procedural_monster() -> void:
	_monster_root = Node3D.new()
	_monster_root.name = "ProceduralCreature"
	add_child(_monster_root)

	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.06
	noise.fractal_octaves = 3

	var noise_tex := NoiseTexture2D.new()
	noise_tex.width = 256
	noise_tex.height = 256
	noise_tex.seamless = true
	noise_tex.noise = noise

	var normal_tex := NoiseTexture2D.new()
	normal_tex.width = 256
	normal_tex.height = 256
	normal_tex.seamless = true
	normal_tex.as_normal_map = true
	normal_tex.bump_strength = 3.2
	normal_tex.noise = noise

	var pale_skin_mat := StandardMaterial3D.new()
	pale_skin_mat.albedo_color = Color(0.60, 0.54, 0.52)
	pale_skin_mat.albedo_texture = noise_tex
	pale_skin_mat.normal_enabled = true
	pale_skin_mat.normal_texture = normal_tex
	pale_skin_mat.roughness = 0.84
	pale_skin_mat.metallic = 0.0
	pale_skin_mat.emission_enabled = true
	pale_skin_mat.emission = Color(0.26, 0.21, 0.20)
	pale_skin_mat.emission_energy_multiplier = 0.14

	var pale_dark_mat := StandardMaterial3D.new()
	pale_dark_mat.albedo_color = Color(0.40, 0.34, 0.33)
	pale_dark_mat.normal_enabled = true
	pale_dark_mat.normal_texture = normal_tex
	pale_dark_mat.roughness = 0.88

	var blood_mat := StandardMaterial3D.new()
	blood_mat.albedo_color = Color(0.38, 0.03, 0.03)
	blood_mat.roughness = 0.20
	blood_mat.metallic = 0.05
	blood_mat.emission_enabled = true
	blood_mat.emission = Color(0.24, 0.01, 0.01)
	blood_mat.emission_energy_multiplier = 0.22

	var bone_mat := StandardMaterial3D.new()
	bone_mat.albedo_color = Color(0.76, 0.72, 0.65)
	bone_mat.roughness = 0.65

	var hollow_void_mat := StandardMaterial3D.new()
	hollow_void_mat.albedo_color = Color(0.02, 0.02, 0.025)
	hollow_void_mat.roughness = 1.0

	var sclera_mat := StandardMaterial3D.new()
	sclera_mat.albedo_color = Color(0.88, 0.85, 0.80)
	sclera_mat.roughness = 0.18
	sclera_mat.emission_enabled = true
	sclera_mat.emission = Color(0.48, 0.45, 0.42)
	sclera_mat.emission_energy_multiplier = 0.26

	var pupil_mat := StandardMaterial3D.new()
	pupil_mat.albedo_color = Color(0.01, 0.01, 0.01)
	pupil_mat.roughness = 0.1

	_torso_node = Node3D.new()
	_torso_node.position = Vector3(0.0, body_height, 0.0)
	_monster_root.add_child(_torso_node)

	var chest_mesh := SphereMesh.new()
	chest_mesh.radius = 0.30
	chest_mesh.height = 0.82
	_add_part(_torso_node, chest_mesh, pale_skin_mat, Vector3(0.0, 0.06, 0.22), Vector3(76.0, 0.0, 0.0), Vector3(0.86, 1.0, 0.74))

	var blood_patch := SphereMesh.new()
	blood_patch.radius = 0.16
	blood_patch.height = 0.36
	_add_part(_torso_node, blood_patch, blood_mat, Vector3(0.0, 0.02, 0.39), Vector3(65.0, 0.0, 0.0), Vector3(0.95, 0.85, 0.35))
	_add_part(_torso_node, blood_patch, blood_mat, Vector3(0.06, 0.20, 0.14), Vector3(80.0, 12.0, 0.0), Vector3(0.55, 0.90, 0.30))

	var waist_mesh := CylinderMesh.new()
	waist_mesh.top_radius = 0.19
	waist_mesh.bottom_radius = 0.15
	waist_mesh.height = 0.72
	_add_part(_torso_node, waist_mesh, pale_dark_mat, Vector3(0.0, -0.04, -0.24), Vector3(88.0, 0.0, 0.0), Vector3(0.80, 1.0, 0.70))

	var hump_mesh := SphereMesh.new()
	hump_mesh.radius = 0.22
	hump_mesh.height = 0.65
	_add_part(_torso_node, hump_mesh, pale_skin_mat, Vector3(0.0, 0.19, 0.08), Vector3(82.0, 0.0, 0.0), Vector3(0.68, 1.0, 0.65))

	for k in range(5):
		var z_off := 0.28 - float(k) * 0.18
		var y_off := 0.34 - absf(float(k) - 1.5) * 0.04
		var spine := CylinderMesh.new()
		spine.top_radius = 0.008
		spine.bottom_radius = 0.028
		spine.height = 0.16 + _rng.randf_range(-0.02, 0.04)
		var mat_use: Material = blood_mat if k == 2 else bone_mat
		_add_part(_torso_node, spine, mat_use, Vector3(0.0, y_off, z_off), Vector3(-22.0 + float(k) * 6.0, 0.0, _rng.randf_range(-8.0, 8.0)))

	for side in [-1.0, 1.0]:
		for r in range(3):
			var rib := CylinderMesh.new()
			rib.top_radius = 0.012
			rib.bottom_radius = 0.016
			rib.height = 0.22
			_add_part(_torso_node, rib, bone_mat, Vector3(side * 0.21, 0.04 + float(r) * 0.03, 0.26 - float(r) * 0.13), Vector3(15.0, side * 12.0, side * 72.0))

	_left_arm_node = _create_dangling_arm(pale_skin_mat, blood_mat, -1.0)
	_left_arm_node.position = Vector3(-0.22, -0.10, 0.34)
	_torso_node.add_child(_left_arm_node)

	_right_arm_node = _create_dangling_arm(pale_skin_mat, blood_mat, 1.0)
	_right_arm_node.position = Vector3(0.22, -0.10, 0.34)
	_torso_node.add_child(_right_arm_node)

	_neck_node = Node3D.new()
	_neck_node.position = Vector3(0.0, 0.08, 0.50)
	_torso_node.add_child(_neck_node)

	var neck_cyl := CylinderMesh.new()
	neck_cyl.top_radius = 0.085
	neck_cyl.bottom_radius = 0.135
	neck_cyl.height = 0.52
	_add_part(_neck_node, neck_cyl, pale_dark_mat, Vector3(0.0, 0.04, 0.18), Vector3(72.0, 0.0, 0.0))

	_head_node = Node3D.new()
	_head_node.position = Vector3(0.0, 0.07, 0.42)
	_neck_node.add_child(_head_node)

	var skull := SphereMesh.new()
	skull.radius = 0.175
	skull.height = 0.42
	_add_part(_head_node, skull, pale_skin_mat, Vector3(0.0, 0.02, -0.02), Vector3(88.0, 0.0, 0.0), Vector3(0.86, 1.05, 0.90))

	var snout := CylinderMesh.new()
	snout.top_radius = 0.048
	snout.bottom_radius = 0.105
	snout.height = 0.46
	_add_part(_head_node, snout, pale_skin_mat, Vector3(0.0, -0.015, 0.25), Vector3(92.0, 0.0, 0.0), Vector3(0.82, 1.0, 0.72))

	var nose := SphereMesh.new()
	nose.radius = 0.036
	nose.height = 0.06
	_add_part(_head_node, nose, hollow_void_mat, Vector3(0.0, 0.005, 0.475), Vector3.ZERO, Vector3(1.15, 0.85, 0.80))

	var snout_blood := SphereMesh.new()
	snout_blood.radius = 0.062
	snout_blood.height = 0.22
	_add_part(_head_node, snout_blood, blood_mat, Vector3(0.0, -0.045, 0.34), Vector3(90.0, 0.0, 0.0), Vector3(0.88, 1.0, 0.42))

	for side in [-1.0, 1.0]:
		var ear := CylinderMesh.new()
		ear.top_radius = 0.012
		ear.bottom_radius = 0.048
		ear.height = 0.19
		_add_part(_head_node, ear, pale_dark_mat, Vector3(side * 0.12, 0.14, -0.07), Vector3(-28.0, side * 12.0, side * -32.0), Vector3(0.75, 1.0, 0.55))

	for side in [-1.0, 1.0]:
		var y_eye := 0.068 if side < 0.0 else 0.060
		var eye_pos := Vector3(side * 0.092, y_eye, 0.144)

		var socket := SphereMesh.new()
		socket.radius = 0.029
		socket.height = 0.058
		_add_part(_head_node, socket, hollow_void_mat, eye_pos + Vector3(0.0, 0.0, -0.006), Vector3.ZERO, Vector3(1.05, 1.05, 0.55))

		var sclera := SphereMesh.new()
		sclera.radius = 0.022
		sclera.height = 0.044
		_add_part(_head_node, sclera, sclera_mat, eye_pos)

		var pupil := SphereMesh.new()
		pupil.radius = 0.0045
		pupil.height = 0.009
		_add_part(_head_node, pupil, pupil_mat, eye_pos + Vector3(side * 0.001, 0.0, 0.0205))

	_jaw_node = Node3D.new()
	_jaw_node.position = Vector3(0.0, -0.06, 0.06)
	_head_node.add_child(_jaw_node)

	var lower_jaw := CylinderMesh.new()
	lower_jaw.top_radius = 0.034
	lower_jaw.bottom_radius = 0.078
	lower_jaw.height = 0.39
	_add_part(_jaw_node, lower_jaw, pale_skin_mat, Vector3(0.0, -0.02, 0.19), Vector3(92.0, 0.0, 0.0), Vector3(0.78, 1.0, 0.52))

	var hip_offsets: Array[Vector3] = [
		Vector3(-0.24, -0.04, 0.30),
		Vector3(0.24, -0.04, 0.30),
		Vector3(-0.26, -0.06, -0.32),
		Vector3(0.26, -0.06, -0.32)
	]
	var rest_foot_offsets: Array[Vector3] = [
		Vector3(-1.25, 0.0, 1.05),
		Vector3(1.25, 0.0, 1.05),
		Vector3(-1.35, 0.0, -1.10),
		Vector3(1.35, 0.0, -1.10)
	]

	for i in range(4):
		var hip := Node3D.new()
		hip.position = hip_offsets[i]
		_torso_node.add_child(hip)

		var upper := _create_limb_segment(1.0, 0.068, 0.042, pale_skin_mat, pale_dark_mat)
		_monster_root.add_child(upper)

		var lower := _create_limb_segment(1.0, 0.042, 0.018, pale_dark_mat, blood_mat)
		_monster_root.add_child(lower)

		var start_foot: Vector3 = global_position + rest_foot_offsets[i]
		_legs.append({
			"hip": hip,
			"upper": upper,
			"lower": lower,
			"rest_offset": rest_foot_offsets[i],
			"foot_pos": start_foot,
			"step_from": start_foot,
			"step_to": start_foot,
			"stepping": false,
			"step_t": 0.0,
			"step_height": 0.42,
			"side": -1.0 if i % 2 == 0 else 1.0,
			"erratic_bias": _rng.randf_range(0.86, 1.20)
		})


func _create_dangling_arm(skin_mat: Material, tip_mat: Material, side: float) -> Node3D:
	var arm_root := Node3D.new()
	var upper_arm := CylinderMesh.new()
	upper_arm.top_radius = 0.028
	upper_arm.bottom_radius = 0.020
	upper_arm.height = 0.48
	_add_part(arm_root, upper_arm, skin_mat, Vector3(side * 0.03, -0.22, 0.02), Vector3(10.0, 0.0, side * 10.0))

	var forearm := CylinderMesh.new()
	forearm.top_radius = 0.020
	forearm.bottom_radius = 0.013
	forearm.height = 0.44
	_add_part(arm_root, forearm, tip_mat, Vector3(side * 0.05, -0.60, 0.10), Vector3(26.0, 0.0, side * -6.0))

	return arm_root


func _create_limb_segment(length: float, top_r: float, bot_r: float, main_mat: Material, joint_mat: Material) -> Node3D:
	var pivot := Node3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = top_r
	cyl.bottom_radius = bot_r
	cyl.height = length
	_add_part(pivot, cyl, main_mat, Vector3(0.0, 0.0, -length * 0.5), Vector3(90.0, 0.0, 0.0))

	var joint := SphereMesh.new()
	joint.radius = bot_r * 1.35
	joint.height = bot_r * 2.7
	_add_part(pivot, joint, joint_mat, Vector3(0.0, 0.0, -length))

	return pivot


func _process(delta: float) -> void:
	_update_creepy_body_and_head(delta)
	_update_procedural_legs(delta)


func _update_creepy_body_and_head(delta: float) -> void:
	if not _torso_node or not _head_node:
		return

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	_limp_phase += delta * (3.0 + horiz_speed * 1.15)

	var limp_strength := 1.45 if (current_state == State.KILL_APPROACH and not _kill_hard_chase) else 1.0
	var limp_y := (sin(_limp_phase) * 0.08 + sin(_limp_phase * 2.3) * 0.04) * creepy_erratic_twitch * limp_strength
	var erratic_roll := (sin(_limp_phase * 0.85) * 0.11 + cos(_limp_phase * 2.7) * 0.05) * creepy_erratic_twitch
	var erratic_pitch := sin(_limp_phase * 1.4) * 0.06 * creepy_erratic_twitch

	var tilt_roll_bonus := 0.0
	var tilt_pitch_bonus := 0.0
	if current_state == State.STARE_DOWN:
		tilt_roll_bonus = 0.38
		tilt_pitch_bonus = 0.15
	elif current_state == State.KILL_APPROACH:
		if _kill_hard_chase:
			tilt_roll_bonus = 0.12
			tilt_pitch_bonus = 0.32
		else:
			tilt_roll_bonus = -0.62
			tilt_pitch_bonus = 0.18

	var target_body_y := body_height + limp_y + (_leg_stretch - 1.0) * 0.65
	_torso_node.position.y = lerpf(_torso_node.position.y, target_body_y, 12.0 * delta)
	_torso_node.rotation.z = lerpf(_torso_node.rotation.z, erratic_roll, 10.0 * delta)
	_torso_node.rotation.x = lerpf(_torso_node.rotation.x, erratic_pitch + tilt_pitch_bonus, 10.0 * delta)

	var t_ms := Time.get_ticks_msec() * 0.001
	if _left_arm_node and _right_arm_node:
		var arm_reach := 0.35 if _kill_hard_chase else (0.28 if (current_state == State.INVESTIGATE or current_state == State.KILL_APPROACH) else 0.0)
		_left_arm_node.rotation.x = sin(t_ms * 5.6) * 0.16 + arm_reach
		_right_arm_node.rotation.x = cos(t_ms * 5.1) * 0.16 + arm_reach
		_left_arm_node.rotation.z = sin(t_ms * 9.1) * 0.10
		_right_arm_node.rotation.z = -sin(t_ms * 8.4) * 0.10

	if _jaw_node:
		var target_jaw_deg := 8.0 + sin(t_ms * 2.6) * 3.5
		if _kill_hard_chase:
			target_jaw_deg = 42.0 + sin(t_ms * 34.0) * 8.0
		elif current_state == State.INVESTIGATE:
			target_jaw_deg = 32.0 + sin(t_ms * 26.0) * 6.0
		elif current_state == State.KILL_APPROACH:
			target_jaw_deg = 22.0 + sin(t_ms * 16.0) * 6.0
		elif current_state == State.STARE_DOWN:
			target_jaw_deg = 18.0 + sin(t_ms * 16.0) * 5.0
		elif current_state == State.SEARCH:
			target_jaw_deg = 13.0 + sin(t_ms * 9.0) * 4.0
		_jaw_node.rotation_degrees.x = lerpf(_jaw_node.rotation_degrees.x, target_jaw_deg, 18.0 * delta)

	var cam := get_viewport().get_camera_3d()
	if not cam:
		return

	var to_cam := cam.global_position - _head_node.global_position
	var flat_cam := Vector3(to_cam.x, 0.0, to_cam.z)
	if flat_cam.length_squared() < 0.001:
		return
	flat_cam = flat_cam.normalized()

	var body_forward := Vector3(global_transform.basis.z.x, 0.0, global_transform.basis.z.z).normalized()
	var angle_diff := body_forward.signed_angle_to(flat_cam, Vector3.UP)
	var max_yaw := deg_to_rad(max_head_yaw_deg)
	var clamped_yaw := clampf(angle_diff, -max_yaw, max_yaw)

	var twitch := 0.0
	if current_state == State.STARE_DOWN or current_state == State.KILL_APPROACH:
		var tw_speed := 0.09 if _kill_hard_chase else 0.055
		var tw_amp := 0.11 if _kill_hard_chase else 0.085
		twitch = sin(Time.get_ticks_msec() * tw_speed) * tw_amp * creepy_erratic_twitch
	elif current_state == State.SEARCH or (player and global_position.distance_to(player.global_position) < room_tension_radius):
		twitch = sin(Time.get_ticks_msec() * 0.037) * 0.045 * creepy_erratic_twitch

	var horiz_dist := maxf(Vector2(to_cam.x, to_cam.z).length(), 0.2)
	var target_pitch := clampf(-atan2(to_cam.y, horiz_dist), -0.75, 0.75)

	_head_node.rotation.y = lerp_angle(_head_node.rotation.y, clamped_yaw + twitch, head_turn_speed * delta)
	_head_node.rotation.x = lerpf(_head_node.rotation.x, target_pitch, head_turn_speed * delta)
	_head_node.rotation.z = lerpf(_head_node.rotation.z, -_torso_node.rotation.z * 0.85 + tilt_roll_bonus, 12.0 * delta)


func _update_procedural_legs(delta: float) -> void:
	_leg_step_lock_timer = maxf(_leg_step_lock_timer - delta, 0.0)
	_step_sound_cooldown = maxf(_step_sound_cooldown - delta, 0.0)

	var target_stretch := 1.0
	if _kill_hard_chase:
		target_stretch = max_chase_leg_stretch
	elif current_state == State.KILL_APPROACH:
		target_stretch = 1.35
	_leg_stretch = lerpf(_leg_stretch, target_stretch, 5.5 * delta)

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var move_dir := Vector3(velocity.x, 0.0, velocity.z)
	if move_dir.length_squared() > 0.05:
		move_dir = move_dir.normalized()
	else:
		move_dir = Vector3.ZERO

	var space := get_world_3d().direct_space_state
	var speed_scale := clampf(horiz_speed / 4.5, 0.45, 3.0)
	var speed_ratio := clampf(horiz_speed / maxf(kill_max_chase_speed, 1.0), 0.0, 1.0)

	for i in range(4):
		var leg: Dictionary = _legs[i]
		var hip: Node3D = leg["hip"]
		var upper: Node3D = leg["upper"]
		var lower: Node3D = leg["lower"]

		var rest_off: Vector3 = leg["rest_offset"]
		var stretched_rest := Vector3(rest_off.x * _leg_stretch, rest_off.y, rest_off.z * _leg_stretch)
		var world_rest: Vector3 = global_transform * stretched_rest

		var lead: Vector3 = move_dir * (0.42 * speed_scale * float(leg["erratic_bias"]))
		var desired_xz := world_rest + lead
		var ground_target := _raycast_floor_point(space, desired_xz)

		var foot_pos: Vector3 = leg["foot_pos"]

		if leg["stepping"]:
			var dur := maxf(step_duration / speed_scale, 0.075)
			leg["step_t"] = float(leg["step_t"]) + delta / dur
			var t := clampf(float(leg["step_t"]), 0.0, 1.0)
			var smooth_t := t * t * (3.0 - 2.0 * t)
			var cur_pos := (leg["step_from"] as Vector3).lerp(ground_target, smooth_t)
			cur_pos.y += sin(t * PI) * float(leg["step_height"]) * _leg_stretch
			foot_pos = cur_pos

			if t >= 1.0:
				leg["stepping"] = false
				foot_pos = ground_target
				_play_leg_step_sound(foot_pos, horiz_speed)
		else:
			var dist_away := Vector2(foot_pos.x - ground_target.x, foot_pos.z - ground_target.z).length()
			var trigger := step_trigger_dist * float(leg["erratic_bias"]) * _leg_stretch
			var stepping_count := 0
			for other in _legs:
				if other["stepping"]:
					stepping_count += 1

			var should_step := (horiz_speed > 0.15 and dist_away > trigger) or dist_away > trigger * 1.45
			if should_step and stepping_count < 2 and _leg_step_lock_timer <= 0.0:
				leg["stepping"] = true
				leg["step_t"] = 0.0
				leg["step_from"] = foot_pos
				var sloppy_offset := Vector3(
					_rng.randf_range(-0.20, 0.20) * creepy_erratic_twitch,
					0.0,
					_rng.randf_range(-0.20, 0.20) * creepy_erratic_twitch
				)
				leg["step_to"] = _raycast_floor_point(space, ground_target + sloppy_offset)
				leg["step_height"] = _rng.randf_range(0.30, 0.56)
				_leg_step_lock_timer = lerpf(0.28, 0.045, speed_ratio)

		leg["foot_pos"] = foot_pos

		var hip_pos := hip.global_position
		var knee_pos := _solve_two_bone_ik(hip_pos, foot_pos, leg_upper_len * _leg_stretch, leg_lower_len * _leg_stretch, float(leg["side"]))

		var upper_len := clampf(hip_pos.distance_to(knee_pos), 0.35, leg_upper_len * _leg_stretch)
		upper.global_position = hip_pos
		if upper_len > 0.01:
			upper.look_at(knee_pos, Vector3.UP)
			upper.scale = Vector3(1.0, 1.0, upper_len)

		var lower_len := clampf(knee_pos.distance_to(foot_pos), 0.35, leg_lower_len * _leg_stretch)
		lower.global_position = knee_pos
		if lower_len > 0.01:
			lower.look_at(foot_pos, Vector3.UP)
			lower.scale = Vector3(1.0, 1.0, lower_len)


func _raycast_floor_point(space: PhysicsDirectSpaceState3D, target_pos: Vector3) -> Vector3:
	var from := Vector3(target_pos.x, global_position.y + 0.4, target_pos.z)
	var to := Vector3(target_pos.x, global_position.y - 5.0, target_pos.z)
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [self]
	if player:
		q.exclude.append(player)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		return hit["position"]
	return Vector3(target_pos.x, global_position.y, target_pos.z)


func _solve_two_bone_ik(hip_pos: Vector3, foot_pos: Vector3, _len1: float, _len2: float, side_sign: float) -> Vector3:
	var mid := (hip_pos + foot_pos) * 0.5
	var side_dir := global_transform.basis.x * side_sign
	return mid + side_dir * 0.72 * _leg_stretch + Vector3.UP * 0.35


func _setup_step_audio_bus() -> void:
	_step_bus_idx = AudioServer.get_bus_index(STEP_BUS_NAME)
	if _step_bus_idx == -1:
		AudioServer.add_bus(-1)
		_step_bus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_step_bus_idx, STEP_BUS_NAME)
		AudioServer.set_bus_send(_step_bus_idx, "Master")

	if AudioServer.get_bus_effect_count(_step_bus_idx) == 0:
		_step_lowpass = AudioEffectLowPassFilter.new()
		_step_lowpass.cutoff_hz = 18000.0
		_step_lowpass.resonance = 0.45
		AudioServer.add_bus_effect(_step_bus_idx, _step_lowpass)
	else:
		_step_lowpass = AudioServer.get_bus_effect(_step_bus_idx, 0) as AudioEffectLowPassFilter
		if not _step_lowpass:
			_step_lowpass = AudioEffectLowPassFilter.new()
			_step_lowpass.cutoff_hz = 18000.0
			_step_lowpass.resonance = 0.45
			AudioServer.add_bus_effect(_step_bus_idx, _step_lowpass)


func _update_step_occlusion(delta: float) -> void:
	if _step_bus_idx == -1 or not _step_lowpass or not player:
		return

	var cam := get_viewport().get_camera_3d()
	var listener_pos := cam.global_position if cam else (player.global_position + Vector3.UP * 1.4)
	var monster_pos := global_position + Vector3.UP * 1.0

	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(listener_pos, monster_pos)
	q.exclude = [self, player]
	var occluded := not space.intersect_ray(q).is_empty()

	var dist := listener_pos.distance_to(monster_pos)
	var dist_t := clampf(dist / maxf(footstep_max_distance, 1.0), 0.0, 1.0)

	var open_cutoff := lerpf(18000.0, 2600.0, dist_t)
	var wall_cutoff := lerpf(wall_muffle_cutoff_hz, 240.0, dist_t)
	var target_cutoff := wall_cutoff if occluded else open_cutoff
	var target_bus_db := (wall_muffle_volume_db - dist_t * 3.0) if occluded else 0.0

	_current_cutoff_hz = lerpf(_current_cutoff_hz, target_cutoff, 8.0 * delta)
	_current_bus_db = lerpf(_current_bus_db, target_bus_db, 8.0 * delta)

	_step_lowpass.cutoff_hz = clampf(_current_cutoff_hz, 180.0, 20000.0)
	AudioServer.set_bus_volume_db(_step_bus_idx, _current_bus_db)


func _play_leg_step_sound(foot_pos: Vector3, horiz_speed: float) -> void:
	if not _step_player_3d or not _step_player_3d.stream:
		return
	if horiz_speed < 0.15 or _step_sound_cooldown > 0.0:
		return
	if player and foot_pos.distance_to(player.global_position) > footstep_max_distance * 1.15:
		return

	_step_player_3d.global_position = foot_pos
	if horiz_speed < 2.8:
		_step_player_3d.pitch_scale = _rng.randf_range(0.92, 1.02)
		_step_player_3d.volume_db = 2.0
		_step_sound_cooldown = 0.42
	elif horiz_speed < 7.5:
		_step_player_3d.pitch_scale = _rng.randf_range(1.05, 1.16)
		_step_player_3d.volume_db = 1.5
		_step_sound_cooldown = 0.25
	else:
		_step_player_3d.pitch_scale = _rng.randf_range(1.22, 1.38)
		_step_player_3d.volume_db = 5.0
		_step_sound_cooldown = 0.09

	_step_player_3d.play()


func _setup_procedural_audio() -> void:
	var step_stream: AudioStream = footstep_sound
	if step_stream == null:
		for path in FOOTSTEP_RES_PATHS:
			if ResourceLoader.exists(path):
				step_stream = load(path) as AudioStream
				if step_stream != null:
					print("Stalker: загружен звук шага -> ", path)
					break

	if step_stream == null:
		step_stream = _generate_footstep_wav()
		print("Stalker: свой звук шага не найден (res://monster_step.wav/.ogg/.mp3), используется встроенный.")

	_step_player_3d = AudioStreamPlayer3D.new()
	_step_player_3d.stream = step_stream
	_step_player_3d.bus = STEP_BUS_NAME
	_step_player_3d.max_distance = footstep_max_distance
	_step_player_3d.unit_size = footstep_unit_size
	_step_player_3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_step_player_3d.attenuation_filter_cutoff_hz = 20000.0
	_step_player_3d.max_polyphony = 3
	add_child(_step_player_3d)

	_heartbeat_player = AudioStreamPlayer.new()
	_heartbeat_player.stream = _generate_heartbeat_wav()
	add_child(_heartbeat_player)

	_ambient_player = AudioStreamPlayer.new()
	_ambient_player.stream = _generate_ambient_drone_wav()
	_ambient_player.volume_db = -13.0
	add_child(_ambient_player)
	_ambient_player.play()


func _setup_side_threat_ui() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 5
	add_child(canvas)

	_left_signal = TextureRect.new()
	_left_signal.texture = _create_side_arc_texture(true)
	_left_signal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_left_signal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_signal.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_left_signal.offset_left = 18
	_left_signal.offset_right = 72
	_left_signal.offset_top = -130
	_left_signal.offset_bottom = 130
	_left_signal.modulate = Color(1.0, 0.25, 0.2, 0.0)
	canvas.add_child(_left_signal)

	_right_signal = TextureRect.new()
	_right_signal.texture = _create_side_arc_texture(false)
	_right_signal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_right_signal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_right_signal.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_right_signal.offset_left = -72
	_right_signal.offset_right = -18
	_right_signal.offset_top = -130
	_right_signal.offset_bottom = 130
	_right_signal.modulate = Color(1.0, 0.25, 0.2, 0.0)
	canvas.add_child(_right_signal)


func _create_side_arc_texture(is_left: bool) -> ImageTexture:
	var w := 54
	var h := 260
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var ny := (float(y) / float(h - 1)) * 2.0 - 1.0
		var vert_fade := clampf(1.0 - ny * ny, 0.0, 1.0)
		var curve_x := (0.26 if is_left else 0.74) + (0.48 if is_left else -0.48) * (ny * ny)
		for x in range(w):
			var nx := float(x) / float(w - 1)
			var dist := absf(nx - curve_x)
			var line := clampf(1.0 - (dist / 0.20), 0.0, 1.0)
			var glow := clampf(1.0 - (dist / 0.52), 0.0, 1.0) * 0.42
			var alpha := clampf((line + glow) * vert_fade, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


func _update_side_threat_ui(delta: float) -> void:
	if not _left_signal or not _right_signal:
		return

	if not player or player.get("is_knocked_out"):
		_left_signal.modulate.a = lerpf(_left_signal.modulate.a, 0.0, 12.0 * delta)
		_right_signal.modulate.a = lerpf(_right_signal.modulate.a, 0.0, 12.0 * delta)
		return

	var to_monster := global_position - player.global_position
	var horiz_dist := Vector2(to_monster.x, to_monster.z).length()
	var y_diff := absf(to_monster.y)

	if horiz_dist > threat_detect_distance or y_diff > 3.5:
		_left_signal.modulate.a = lerpf(_left_signal.modulate.a, 0.0, 8.0 * delta)
		_right_signal.modulate.a = lerpf(_right_signal.modulate.a, 0.0, 8.0 * delta)
		return

	var closeness := clampf(1.0 - (horiz_dist / maxf(threat_detect_distance, 0.1)), 0.0, 1.0)

	var cam := get_viewport().get_camera_3d()
	var basis_ref := cam.global_transform.basis if cam else player.global_transform.basis
	var flat_dir := Vector3(to_monster.x, 0.0, to_monster.z).normalized()
	var right_vec := Vector3(basis_ref.x.x, 0.0, basis_ref.x.z).normalized()
	var side_dot := flat_dir.dot(right_vec)

	var left_weight := clampf(0.55 - side_dot * 0.85, 0.0, 1.0)
	var right_weight := clampf(0.55 + side_dot * 0.85, 0.0, 1.0)

	var pulse_speed := lerpf(5.0, 28.0 if _kill_hard_chase else (22.0 if current_state == State.KILL_APPROACH else 18.0), closeness)
	var pulse := 0.72 + 0.28 * sin(Time.get_ticks_msec() * 0.001 * pulse_speed)

	var is_high_alert := (current_state == State.INVESTIGATE or current_state == State.STARE_DOWN or current_state == State.KILL_APPROACH)
	var alert_color := Color(1.0, 0.08, 0.08) if is_high_alert else Color(1.0, 0.65, 0.35)
	var max_alpha := lerpf(0.3, 1.0, closeness) * pulse

	var target_left_a := max_alpha * left_weight
	var target_right_a := max_alpha * right_weight

	_left_signal.modulate = Color(alert_color.r, alert_color.g, alert_color.b, lerpf(_left_signal.modulate.a, target_left_a, 12.0 * delta))
	_right_signal.modulate = Color(alert_color.r, alert_color.g, alert_color.b, lerpf(_right_signal.modulate.a, target_right_a, 12.0 * delta))


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

	path_timer -= delta
	_stare_cooldown_timer = maxf(_stare_cooldown_timer - delta, 0.0)

	if player and player.get("is_knocked_out"):
		if current_state != State.PATROL:
			current_state = State.PATROL
			_kill_hard_chase = false
			_pick_far_patrol_target()

	_check_hearing()

	if _should_enter_kill_approach():
		_enter_kill_approach()

	match current_state:
		State.KILL_APPROACH:
			_process_kill_approach(delta)

		State.INVESTIGATE:
			if path_timer <= 0.0:
				var nav_map := get_world_3d().navigation_map
				nav_agent.target_position = NavigationServer3D.map_get_closest_point(nav_map, last_heard_pos)
				path_timer = 0.15

			var active_chase_speed := kill_max_chase_speed if _kill_hard_chase else chase_speed
			_move_along_path(active_chase_speed, delta)

			if not _kill_hard_chase and (nav_agent.is_navigation_finished() or global_position.distance_to(last_heard_pos) < 1.6):
				current_state = State.SEARCH
				_search_points_left = search_checks
				_search_pause_timer = 0.65
				_pick_search_point()

		State.SEARCH:
			if _search_pause_timer > 0.0:
				_search_pause_timer -= delta
				velocity.x = move_toward(velocity.x, 0.0, acceleration * delta)
				velocity.z = move_toward(velocity.z, 0.0, acceleration * delta)
				rotation.y += sin(Time.get_ticks_msec() * 0.006) * 2.2 * delta
			else:
				_move_along_path(search_speed, delta)
				if nav_agent.is_navigation_finished():
					_search_points_left -= 1
					if _search_points_left > 0:
						_search_pause_timer = 0.85
						_pick_search_point()
					else:
						if _can_trigger_stare_down() and _rng.randf() <= stare_chance:
							_enter_stare_down()
						else:
							current_state = State.PATROL
							_pick_far_patrol_target()

		State.STARE_DOWN:
			_process_stare_down(delta)

		State.PATROL:
			if nav_agent.is_navigation_finished():
				if _can_trigger_stare_down() and _rng.randf() <= stare_chance:
					_enter_stare_down()
				else:
					_pick_new_patrol_target()
			_move_along_path(patrol_speed, delta)

	if is_on_floor():
		handle_stairs(delta)

	move_and_slide()
	_update_step_occlusion(delta)
	_update_audio(delta)
	_update_side_threat_ui(delta)


func _should_enter_kill_approach() -> bool:
	if not player or player.get("is_knocked_out"):
		return false
	if current_state == State.KILL_APPROACH or current_state == State.STARE_DOWN:
		return false
	var y_diff := absf(player.global_position.y - global_position.y)
	if y_diff > 1.8:
		return false
	var dist := global_position.distance_to(player.global_position)
	var trigger_dist := kill_approach_trigger_dist if (current_state == State.INVESTIGATE or current_state == State.SEARCH) else (catch_distance + 2.0)
	return dist <= trigger_dist and _has_clear_line_to_player()


func _enter_kill_approach() -> void:
	current_state = State.KILL_APPROACH
	_kill_stalk_timer = kill_stalk_duration
	_kill_hard_chase = false
	_kill_lost_sight_timer = 0.0
	path_timer = 0.0


func _process_kill_approach(delta: float) -> void:
	if not player or player.get("is_knocked_out"):
		current_state = State.PATROL
		_kill_hard_chase = false
		_pick_far_patrol_target()
		return

	var to_player := player.global_position - global_position
	var flat_dist := Vector2(to_player.x, to_player.z).length()
	var y_diff := absf(to_player.y)
	var has_los := _has_clear_line_to_player()

	if has_los:
		_kill_lost_sight_timer = 0.0
	else:
		_kill_lost_sight_timer += delta

	if not _kill_hard_chase:
		_kill_stalk_timer -= delta
		if _kill_stalk_timer <= 0.0 or _kill_lost_sight_timer > kill_lost_sight_grace:
			_kill_hard_chase = true

	var target_spd := kill_max_chase_speed if _kill_hard_chase else kill_stalk_speed

	if has_los:
		var flat_dir := Vector3(to_player.x, 0.0, to_player.z).normalized()
		velocity.x = lerp(velocity.x, flat_dir.x * target_spd, acceleration * delta)
		velocity.z = lerp(velocity.z, flat_dir.z * target_spd, acceleration * delta)
		if flat_dist > 0.05:
			var look_angle := atan2(to_player.x, to_player.z)
			rotation.y = lerp_angle(rotation.y, look_angle, (10.0 if _kill_hard_chase else 6.0) * delta)
	else:
		if path_timer <= 0.0:
			var nav_map := get_world_3d().navigation_map
			nav_agent.target_position = NavigationServer3D.map_get_closest_point(nav_map, player.global_position)
			path_timer = 0.12
		_move_along_path(target_spd, delta)

	if flat_dist <= catch_distance and y_diff <= 1.6 and has_los:
		player.get_knocked_out(global_position)
		current_state = State.PATROL
		_kill_hard_chase = false
		_pick_far_patrol_target()


func _can_trigger_stare_down() -> bool:
	if not player or player.get("is_knocked_out"):
		return false
	if _stare_cooldown_timer > 0.0:
		return false
	var y_diff := absf(player.global_position.y - global_position.y)
	if y_diff > 1.8:
		return false
	var dist := global_position.distance_to(player.global_position)
	return dist <= stare_max_trigger_dist and _has_clear_line_to_player()


func _enter_stare_down() -> void:
	current_state = State.STARE_DOWN
	_stare_timer = stare_duration
	_stare_cooldown_timer = stare_cooldown
	_stare_arrived = false
	_stare_approach_timer = 3.0
	path_timer = 0.0


func _process_stare_down(delta: float) -> void:
	if not player or player.get("is_knocked_out"):
		current_state = State.PATROL
		_pick_far_patrol_target()
		return

	var to_player := player.global_position - global_position
	var flat_dist := Vector2(to_player.x, to_player.z).length()

	if not _stare_arrived and flat_dist > stare_stand_distance and _stare_approach_timer > 0.0:
		_stare_approach_timer -= delta
		if path_timer <= 0.0:
			var nav_map := get_world_3d().navigation_map
			var dir_from_player := Vector3(-to_player.x, 0.0, -to_player.z).normalized()
			var stand_spot := player.global_position + dir_from_player * stare_stand_distance
			nav_agent.target_position = NavigationServer3D.map_get_closest_point(nav_map, stand_spot)
			path_timer = 0.2
		_move_along_path(stare_approach_speed, delta)
		return

	_stare_arrived = true
	velocity.x = move_toward(velocity.x, 0.0, acceleration * delta)
	velocity.z = move_toward(velocity.z, 0.0, acceleration * delta)

	if flat_dist > 0.05:
		var look_angle := atan2(to_player.x, to_player.z)
		rotation.y = lerp_angle(rotation.y, look_angle, 3.5 * delta)

	_stare_timer -= delta
	if _stare_timer <= 0.0:
		current_state = State.PATROL
		_pick_far_patrol_target()


func _pick_far_patrol_target() -> void:
	var nav_map := get_world_3d().navigation_map
	if not player:
		_pick_new_patrol_target()
		return

	var away_dir := global_position - player.global_position
	away_dir.y = 0.0
	if away_dir.length_squared() < 0.01:
		away_dir = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
	away_dir = away_dir.normalized()

	var best_point := global_position
	var best_dist := -1.0
	for _attempt in range(6):
		var spread := away_dir.rotated(Vector3.UP, randf_range(-1.1, 1.1))
		var candidate := player.global_position + spread * randf_range(15.0, patrol_radius)
		var snapped := NavigationServer3D.map_get_closest_point(nav_map, candidate)
		var d := snapped.distance_to(player.global_position)
		if d > best_dist:
			best_dist = d
			best_point = snapped

	nav_agent.target_position = best_point


func _update_audio(delta: float) -> void:
	var dist_to_player := global_position.distance_to(player.global_position) if player else 999.0

	if player and not player.get("is_knocked_out"):
		var monster_panic := clampf(1.0 - (dist_to_player / heartbeat_max_distance), 0.0, 1.0)
		if current_state == State.KILL_APPROACH:
			if _kill_hard_chase:
				monster_panic = 1.0
			else:
				var stalk_progress := 1.0 - clampf(_kill_stalk_timer / maxf(kill_stalk_duration, 0.1), 0.0, 1.0)
				monster_panic = lerpf(0.72, 1.0, stalk_progress)
		elif current_state == State.STARE_DOWN:
			monster_panic = 0.96
		elif dist_to_player <= room_tension_radius and absf(player.global_position.y - global_position.y) <= 2.2:
			monster_panic = maxf(monster_panic, 0.8)

		var stamina_panic := 0.0
		if sprint_node:
			var cur_stam := float(sprint_node.get("stamina"))
			var max_stam := maxf(float(sprint_node.get("max_stamina")), 1.0)
			var stam_ratio := cur_stam / max_stam
			if stam_ratio < 0.65:
				stamina_panic = clampf((0.65 - stam_ratio) / 0.65, 0.0, 1.0)

		var total_panic := maxf(monster_panic, stamina_panic)
		if total_panic > 0.05:
			var beat_interval := lerpf(1.05, 0.27, total_panic)
			_heart_timer -= delta
			if _heart_timer <= 0.0:
				_heart_timer = beat_interval
				_heartbeat_player.volume_db = lerpf(-16.0, 5.0, total_panic)
				_heartbeat_player.pitch_scale = lerpf(0.95, 1.38, total_panic)
				_heartbeat_player.play()
		else:
			_heart_timer = 0.15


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
	if current_state == State.KILL_APPROACH:
		return

	var noise_radius: float = player.get("current_noise_radius")
	var dist := global_position.distance_to(player.global_position)
	var y_diff := absf(player.global_position.y - global_position.y)
	var player_horiz_speed := Vector2(player.velocity.x, player.velocity.z).length()

	var in_same_room_range := (y_diff <= 1.8 and dist <= room_tension_radius and _has_clear_line_to_player())
	var move_threshold := 0.05 if current_state == State.STARE_DOWN else 0.08
	var heard_micro_movement := in_same_room_range and player_horiz_speed > move_threshold

	var effective_radius := noise_radius * 0.5 if y_diff > 2.2 else noise_radius
	var heard_steps := (noise_radius > 0.0 and dist <= effective_radius)

	if heard_micro_movement or heard_steps:
		var player_vel := Vector3(player.velocity.x, 0.0, player.velocity.z)
		var pred := 0.0 if (y_diff > 2.2 or heard_micro_movement) else prediction_time
		last_heard_pos = player.global_position + player_vel * pred
		if current_state != State.INVESTIGATE:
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
		if global_position.distance_to(nav_agent.target_position) > 1.8:
			next_pos = nav_agent.target_position
		else:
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


# --- Запасной процедурный звук шага ---

func _generate_footstep_wav() -> AudioStreamWAV:
	var mix_rate := 22050
	var duration := 0.24
	var samples := int(mix_rate * duration)
	var echo_delay := int(0.065 * mix_rate)
	var buf := PackedFloat32Array()
	buf.resize(samples)

	for i in range(samples):
		var t := float(i) / mix_rate
		var env := exp(-t * 34.0)
		var freq := lerpf(128.0, 36.0, clampf(t / 0.14, 0.0, 1.0))
		var thud := sin(TAU * freq * t) * 0.85
		var grit := _rng.randf_range(-0.3, 0.3) * exp(-t * 65.0)
		var val := (thud + grit) * env
		buf[i] += val
		if i + echo_delay < samples:
			buf[i + echo_delay] += val * 0.35

	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.data = data
	return wav


func _generate_heartbeat_wav() -> AudioStreamWAV:
	var mix_rate := 22050
	var duration := 0.34
	var samples := int(mix_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t := float(i) / mix_rate
		var s := 0.0
		if t < 0.14:
			s += sin(TAU * 54.0 * t) * exp(-t * 28.0) * 0.9
		if t >= 0.14:
			var t2 := t - 0.14
			s += sin(TAU * 45.0 * t2) * exp(-t2 * 24.0) * 1.0
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.data = data
	return wav


func _generate_ambient_drone_wav() -> AudioStreamWAV:
	var mix_rate := 22050
	var duration := 4.0
	var samples := int(mix_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t := float(i) / mix_rate
		var mod := 0.72 + 0.28 * sin(TAU * 0.25 * t)
		var drone := (sin(TAU * 42.0 * t) * 0.45 + sin(TAU * 63.0 * t) * 0.25 + sin(TAU * 84.0 * t) * 0.12) * mod
		var air := _rng.randf_range(-0.04, 0.04)
		data.encode_s16(i * 2, int(clampf(drone + air, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.data = data
	return wav

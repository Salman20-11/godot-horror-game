extends CharacterBody3D

@export var speed: float = 5.0 # Скорость (будет подстраиваться под игрока)
var player: Node3D = null

func _ready() -> void:
	# 1. Добавляем визуальную капсулу и коллизию кодом, чтобы ничего не настраивать вручную в редакторе
	var mesh_instance = MeshInstance3D.new()
	var capsule_mesh = CapsuleMesh.new()
	capsule_mesh.radius = 0.5
	capsule_mesh.height = 2.0
	mesh_instance.mesh = capsule_mesh
	add_child(mesh_instance)
	
	var col = CollisionShape3D.new()
	var cap_shape = CapsuleShape3D.new()
	cap_shape.radius = 0.5
	cap_shape.height = 2.0
	col.shape = cap_shape
	add_child(col)

	# 2. Ищем игрока
	player = get_tree().current_scene.find_child("Player", true, false)

func _physics_process(delta: float) -> void:
	if not player:
		return

	# Бежим за игроком
	look_at(Vector3(player.global_position.x, global_position.y, player.global_position.z))
	
	var direction = (player.global_position - global_position).normalized()
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	
	# Гравитация
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = 0

	move_and_slide()

	# Перезапуск при касании
	if global_position.distance_to(player.global_position) < 2.0:
		get_tree().reload_current_scene()

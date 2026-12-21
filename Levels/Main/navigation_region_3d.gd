extends Node3D

func _ready() -> void:
	# Ждём 1 физический кадр, чтобы все коллайдеры школы (school_3d) точно загрузились
	await get_tree().physics_frame

	var nav_region := find_child("NavigationRegion3D", true, false) as NavigationRegion3D
	var school := find_child("school_3d", true, false) as Node3D

	if not nav_region:
		push_warning("NavigationRegion3D не найден!")
		return

	# Если school_3d лежит снаружи NavigationRegion3D — переносим внутрь, сохраняя мировые координаты
	if school and school.get_parent() != nav_region:
		school.reparent(nav_region, true)

	# Создаём чистый NavigationMesh с параметрами под нашего Сталкера
	var nav_mesh := NavigationMesh.new()
	nav_mesh.agent_radius = 0.45
	nav_mesh.agent_height = 1.8
	nav_mesh.agent_max_climb = 0.65
	nav_mesh.agent_max_slope = 50.0
	nav_mesh.cell_size = 0.25
	nav_mesh.cell_height = 0.2
	nav_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS

	nav_region.navigation_mesh = nav_mesh
	# Запекаем навигацию в реальном времени (false = в главном потоке, чтобы бот сразу получил готовую карту)
	nav_region.bake_navigation_mesh(false)

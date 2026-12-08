extends EditorScript

func _enter_method() -> void:
    # 1. Удалить старые объекты карты, если они существуют
    var nodes_to_delete = [
        "ArenaGeo", "Cube", "Slope1", "Platform", "Platform1", 
        "Platform2", "Platform3", "Platform4", "Bridge", 
        "BridgePlatform", "BridgePlatform1", "BridgePlatform2", 
        "BridgeSlope", "TooSteep", "TooSteep1"
    ]
    
    var editor = get_editor_interface()
    var root = editor.get_edited_scene_root()
    
    if root == null:
        print("Error: No edited scene root found!")
        return
    
    
    
    for name in nodes_to_delete:
        var node = root.find_child(name, true)
        if node != null:
            root.remove_child(node)
            print("Deleted node: " + name)
    
    # 2. Найти импортированный узел школы "Sketchfab_Scene"
    var school_scene = root.find_child("Sketchfab_Scene", true)
    if school_scene == null:
        print("Error: Could not find Sketchfab_Scene node!")
        return
    
    # 3. Сбросить позицию в Vector3(0, 0, 0)
    school_scene.position = Vector3(0, 0, 0)
    print("Set Sketchfab_Scene position to Vector3(0, 0, 0)")
    
    # 4. Установить масштаб Vector3(0.001, 0.001, 0.001)
    school_scene.scale = Vector3(0.001, 0.001, 0.001)
    print("Set Sketchfab_Scene scale to Vector3(0.001, 0.001, 0.001)")
    
    # 5. Перебрать все MeshInstance3D внутри модели школы и генерировать статические коллизии
    generate_collisions_for_school(school_scene)


func generate_collisions_for_school(node: Node3D) -> void:
    _process_node(node)


func _process_node(node: Node3D) -> void:
    var children = node.get_children()
    
    for child in children:
        if child is MeshInstance3D:
            print("Processing MeshInstance3D: " + child.name)
            
            # Создаем StaticBody3D для коллизии
            var static_body = StaticBody3D.new()
            static_body.name = child.name + "_Collision"
            
            # Добавляем в отредактированную сцену
            var editor = get_editor_interface()
            var root = editor.get_edited_scene_root()
            if root != null:
                root.add_child(static_body)
            
            # Настраиваем CollisionShape3D
            var collision_shape = CollisionShape3D.new()
            static_body.add_child(collision_shape)
            
            # Получаем меш и создаем коллизию на его основе
            var mesh = child.mesh
            if mesh != null:
                _setup_collision_shape(collision_shape, mesh)
            else:
                # Если нет меша, создаем пустой shape (пользователь должен настроить вручную)
                print("  No mesh found for: " + child.name + " - CollisionShape3D left empty")
            
            # Позиция и масштаб коллизии должны совпадать с мешем
            static_body.position = child.position
            static_body.scale = child.scale
            
            # Добавляем в сцену
            if root != null:
                root.add_child(static_body)
            
            print("  Added StaticBody3D + CollisionShape3D for: " + child.name)
        else:
            # Рекурсивно обрабатываем дочерние узлы
            if child.has_method("get_children"):
                _process_node(child)


func _setup_collision_shape(shape: CollisionShape3D, mesh: Object) -> void:
    # Пытаемся создать коллизию на основе меша
    # ИспользуемBoundsBox для базовой коллизии
    var bounds = mesh.get_bound()
    var size = bounds.size
    
    # Создаем BoxShape3D на основе.bounds меша
    var box_shape = BoxShape3D.new()
    box_shape.size = size
    shape.shape = box_shape
    
    print("  Created BoxShape3D collision for: " + shape.owner.name)
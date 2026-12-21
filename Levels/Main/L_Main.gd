extends Node3D

@onready var http_request: HTTPRequest = $HTTPRequest

# Твой личный ключ, который ты скинул, я уже вставил сюда:
var api_key: String = "" 

# Ссылка для общения с моделью Gemini 1.5 Flash
var url: String = "https://googleapis.com" + api_key

func _ready() -> void:
	# Захватываем мышь при старте, чтобы управлять камерой персонажа
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	set_process_input(true)
	
	# Подключаем узел HTTPRequest к нашей функции обработки ответа ИИ
	http_request.request_completed.connect(_on_request_completed)
	
	print("\n[ИИ СИСТЕМА] Скрипт успешно запущен!")
	print("[ИИ СИСТЕМА] Побегайте по карте, а затем НАЖМИТЕ ENTER, чтобы поговорить с ИИ.\n")

func _input(event: InputEvent) -> void:
	# Если нажали Esc (ui_cancel)
	if event.is_action_pressed(&"ui_cancel"):
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			print("Мышь освобождена! Нажмите Esc еще раз, чтобы закрыть игру.")
		else:
			get_tree().quit() # Закрываем игру, если мышь уже была видна
			
	# Если кликнули мышкой по экрану игры — снова захватываем её в игру
	if event is InputEventMouseButton and event.pressed:
		if Input.get_mouse_mode() == Input.MOUSE_MODE_VISIBLE:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
			print("Мышь снова в игре!")

	# НАЖМИТЕ ENTER (клавиша ввода), ЧТОБЫ НАЧАТЬ РАЗГОВОР С ИИ ПРЯМО В ИГРЕ
	if event.is_action_pressed(&"ui_accept"):
		print("\n[ИГРОК] Отправка запроса к ИИ...")
		ask_gemini("Ты — мудрый дух этой пустой 3D локации с платформами. Дай игроку один короткий загадочный совет, куда ему прыгнуть дальше.")

# Функция отправки текста на сервер Google
func ask_gemini(prompt_text: String) -> void:
	var headers = ["Content-Type: application/json"]
	var body = JSON.stringify({
		"contents": [{
			"parts": [{
				"text": prompt_text
			}]
		}]
	})
	var error = http_request.request(url, headers, HTTPClient.METHOD_POST, body)
	if error != OK:
		print("Ошибка при отправке запроса: ", error)

# Функция, которая срабатывает, когда Google присылает ответ обратно
func _on_request_completed(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if response_code == 200:
		var json = JSON.new()
		var error = json.parse(body.get_string_from_utf8())
		if error == OK:
			var response = json.get_data()
			if response.has("candidates") and response["candidates"].size() > 0:
				# Безопасно достаем текст ответа из структуры Google JSON
				var first_candidate = response["candidates"][0]
				if first_candidate.has("content") and first_candidate["content"].has("parts") and first_candidate["content"]["parts"].size() > 0:
					var ai_text = first_candidate["content"]["parts"][0]["text"]
					print("\n=====================================")
					print("📢 РЕПЛИКА ИИ ДУХА ЛОКАЦИИ:")
					print(ai_text)
					print("=====================================\n")
				else:
					print("Ошибка: Пустой текст в ответе ИИ.")
			else:
				print("Ошибка: Сервер не прислал вариантов ответа.")
		else:
			print("Ошибка чтения данных (JSON Parse Error)")
	else:
		print("Сервер вернул ошибку! Код ответа: ", response_code)
		print("Текст ошибки от Google: ", body.get_string_from_utf8())

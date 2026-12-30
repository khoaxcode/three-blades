extends OmniLight3D

# Cường độ sáng cơ bản của lửa trại (dịu hơn để không ám đỏ đường đất)
@export var base_energy: float = 1.75
# Biên độ nhấp nháy
@export var flicker_amount: float = 0.45
# Tốc độ nhấp nháy
@export var flicker_speed: float = 9.0

var _time: float = 0.0


func _process(delta: float) -> void:
	# Tạo hiệu ứng lửa nhấp nháy tự nhiên bằng tổ hợp sóng sin
	_time += delta * flicker_speed
	var wave := sin(_time) * 0.5 + sin(_time * 2.3) * 0.3 + sin(_time * 4.7) * 0.2
	light_energy = maxf(0.2, base_energy + wave * flicker_amount)

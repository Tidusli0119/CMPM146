extends Area2D
signal hit

@export var speed = 800 # How fast the player will move (pixels/sec).
var screen_size # Size of the game window.

# REELING / TENSION
@export var max_tension: float = 100.0
@export var tension_per_reel: float = 18.0
@export var tension_decay_rate: float = 25.0

var hooked_fish: Node = null
var tension: float = 0.0
var rest_position: Vector2 = Vector2.ZERO

var last_bobber_position: Vector2 = Vector2.ZERO
var bobber_speed: float = 0.0
var recent_reel_times: Array[float] = []

# Called when the game starts
func start(pos):
	position = pos
	rest_position = pos
	last_bobber_position = pos
	show()
	$bobber_collision.disabled = false
	
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	screen_size = get_viewport_rect().size
	last_bobber_position = position

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		print("Mouse button event: ", event.button_index, " pressed: ", event.pressed)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	var velocity = Vector2.ZERO # The player's movement vector. i.e., (0,1) for down
	if Input.is_action_just_released("mouse_wheel_down"):
		print("reel pulse")
		velocity = global_position.direction_to($reel_spot.global_position)
		_reel_pulse()
	if Input.is_action_pressed("left_click"):
		position = get_global_mouse_position()
	if velocity.length() > 0:
		velocity = velocity.normalized() * speed
		$bobber.play() # $ is shorthand for get_node(), So in the code above, $AnimatedSprite2D.play() is the same as get_node("AnimatedSprite2D").play().
	else:
		$bobber.stop()
	position += velocity * delta
	position = position.clamp(Vector2.ZERO, screen_size)

	if delta > 0.0:
		bobber_speed = last_bobber_position.distance_to(position) / delta
		last_bobber_position = position

	if hooked_fish and not is_instance_valid(hooked_fish):
		hooked_fish = null
		tension = 0.0
	elif hooked_fish:
		tension = max(0.0, tension - tension_decay_rate * delta)

# REELING / TENSION

func hook_fish(fish: Node) -> bool:
	if hooked_fish != null:
		return false
		
	hooked_fish = fish
	tension = 0.0
	return true
	
func add_tension(amount: float) -> void:
	if hooked_fish == null:
		return
		
	tension += amount
	
	if tension >= max_tension:
		_break_line()
		
func _reel_pulse() -> void:
	recent_reel_times.append(Time.get_ticks_msec() / 1000.0)
	if hooked_fish == null:
		return
		
	add_tension(tension_per_reel)

func _break_line() -> void:
	if hooked_fish and is_instance_valid(hooked_fish):
		hooked_fish.escape_hook()
		
	hooked_fish = null
	tension = 0.0

func _on_body_entered(body: Node2D) -> void:
	if body != hooked_fish:
		return
		
	hit.emit()
	
	if hooked_fish.has_method("on_caught"):
		hooked_fish.on_caught()
	else:
		hooked_fish.queue_free()
	hooked_fish = null
	tension = 0.0
	position = rest_position 

func get_current_tactic() -> String:
	var now: float = Time.get_ticks_msec() / 1000.0
	var fresh: Array[float] = []
	for t in recent_reel_times:
		if now - t <= 1.6:
			fresh.append(t)
	recent_reel_times = fresh

	if recent_reel_times.size() >= 3:
		return "reel_spam"
	if bobber_speed >= 180.0:
		return "drag"
	return "still"

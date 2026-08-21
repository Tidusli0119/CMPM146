extends Line2D

# Ignore all of this
# It's just unimportant fishing line physics


@export var target_a: Node2D
@export var target_b: Node2D

@export var point_count: int = 15
@export var rope_length: float = 300.0
@export var gravity: Vector2 = Vector2(0, 500)
@export var constraint_loops: int = 2 # Higher numbers mean a stiffer rope

var points_pos: Array[Vector2] = []
var points_prev_pos: Array[Vector2] = []
var segment_length: float

func _ready() -> void:
	segment_length = rope_length / float(point_count - 1)
	
	# Initialize point positions at the start
	var start_pos = target_a.global_position if target_a else global_position
	for i in range(point_count):
		points_pos.append(start_pos)
		points_prev_pos.append(start_pos)
		add_point(Vector2.ZERO)

func _process(delta: float) -> void:
	if not target_a or not target_b:
		return
		
	_update_physics(delta)
	_apply_constraints()
	_render_rope()

func _update_physics(delta: float) -> void:
	# Anchor the first and last points to our targets
	points_pos[0] = target_a.global_position
	points_pos[point_count - 1] = target_b.global_position
	
	# Apply Verlet integration & gravity to internal points
	for i in range(1, point_count - 1):
		var velocity = points_pos[i] - points_prev_pos[i]
		points_prev_pos[i] = points_pos[i]
		points_pos[i] += velocity + (gravity * delta * delta)

func _apply_constraints() -> void:
	# Keep points locked to their max segment lengths
	for loop in range(constraint_loops):
		# Always snap ends back to targets during relaxation loops
		points_pos[0] = target_a.global_position
		points_pos[point_count - 1] = target_b.global_position
		
		for i in range(point_count - 1):
			var p1 = points_pos[i]
			var p2 = points_pos[i + 1]
			
			var diff = p1 - p2
			var distance = diff.length()
			if distance == 0.0: continue
			
			var error = distance - segment_length
			var percent = (error / distance) * 0.5
			var offset = diff * percent
			
			# Distribute correction unless it's a fixed endpoint
			if i > 0:
				points_pos[i] -= offset
			if i + 1 < point_count - 1:
				points_pos[i + 1] += offset

func _render_rope() -> void:
	# Convert global physics positions to Line2D local space
	for i in range(point_count):
		set_point_position(i, points_pos[i] - global_position)

extends RigidBody2D

signal bite_requested(fish)


# MOVEMENT / STEERING


@export var speed: float = 150.0
@export var lure_radius: float = 200.0
@export var lure_chance: float = 0.50

@export var max_speed: float = 200.0
@export var max_force: float = 400.0

@export var separation_weight: float = 1.5
@export var alignment_weight: float = 1.0
@export var cohesion_weight: float = 1.0
@export var seek_target_weight: float = 1.2



# BEHAVIOR TREE SETTINGS


@export_category("Behavior Tree")

# Schooling
@export var minimum_school_size: int = 2

# Panic
@export var panic_distance: float = 120.0
@export var bigger_fish_distance: float = 150.0
@export var panic_hook_speed: float = 120.0

# Food
@export var hungry_chance: float = 0.5
@export var food_radius: float = 300.0

# Hook interaction
@export var fake_out_chance: float = 0.35
@export var ignore_hook_chance: float = 0.25
@export var go_for_hook_chance: float = 0.40

# How long the fish spends faking out
@export var fake_out_time: float = 0.5

# Reeling / Struggle (Once Hooked)
@export var hook_pull_strength: float = 80.0
@export var struggle_min_interval: float = 1.0
@export var struggle_max_interval: float = 2.5
@export var struggle_duration: float = 0.4
@export var struggle_tension_amount: float = 20.0



# DNA

var dna = {
	"speed": 150.0,
	"lure_chance": 0.35,
	"lure_radius": 300.0,
	"size": 1.0,
	"strength": 1.0,
	"skittishness": 1.0,
	"flock_chance": 1.0,
	"l_crackbait": 1.0,
	"l_spinerbait": 1.0,
	"l_spoon": 1.0,
	"l_jig": 1.0,
	"l_topwater": 1.0
}

# Set by Main so this fish can inherit weights and read school memory.
var genetics = null
var spawn_time_sec: float = 0.0
var escape_count: int = 0



# REFERENCES


@onready var bobber = get_tree().get_first_node_in_group("bobber")
@onready var flock_area = $flock_area


# STATE


enum FishState {
	SWIMMING,
	PANIC,
	SCHOOLING,
	CHASE_FOOD,
	HOOK_FAKE_OUT,
	HOOK_IGNORE,
	HOOK_APPROACH,
	HOOK_PANIC,
	HOOKED
}

var current_state: FishState = FishState.SWIMMING

var is_lured: bool = false
var is_hungry: bool = false

var hook_behavior_chosen: bool = false
var fake_out_timer: float = 0.0

var previous_bobber_position: Vector2
var bobber_velocity: Vector2 = Vector2.ZERO

var is_struggling: bool = false
var struggle_timer: float = 0.0



# READY

func _ready() -> void:
	var mob_types = Array($fish_avatar.sprite_frames.get_animation_names())

	if mob_types.size() > 0:
		$fish_avatar.animation = mob_types.pick_random()
		$fish_avatar.play()

	add_to_group("living_fish")

	spawn_time_sec = Time.get_ticks_msec() / 1000.0
	apply_dna_to_body()

	# Randomly determine whether this fish is hungry.
	is_hungry = randf() <= hungry_chance

	if bobber:
		previous_bobber_position = bobber.global_position


# Main calls this after instantiate() so inherited genes are in place
# before _ready copies them onto speed / lure_chance / flocking weights.
func apply_genome(new_dna: Dictionary) -> void:
	dna = new_dna.duplicate(true)
	if is_inside_tree():
		apply_dna_to_body()


func apply_dna_to_body() -> void:
	speed = float(dna.get("speed", speed))
	max_speed = speed * 1.25
	lure_chance = float(dna.get("lure_chance", lure_chance))
	lure_radius = float(dna.get("lure_radius", lure_radius))
	fake_out_chance = float(dna.get("fake_out_chance", fake_out_chance))
	separation_weight = float(dna.get("separation_weight", separation_weight))
	alignment_weight = float(dna.get("alignment_weight", alignment_weight))
	cohesion_weight = float(dna.get("cohesion_weight", cohesion_weight))

	if has_node("fish_avatar"):
		$fish_avatar.scale = Vector2(0.2, 0.2) * float(dna.get("size", 1.0))


func get_fitness() -> float:
	var now_sec: float = Time.get_ticks_msec() / 1000.0
	return maxf(0.0, now_sec - spawn_time_sec) + float(escape_count) * 18.0



# PROCESS


func _process(delta: float) -> void:
	update_bobber_velocity(delta)



# PHYSICS


func _physics_process(delta: float) -> void:

	
	
	# 0. HOOKED
	
	
	if current_state == FishState.HOOKED:
		do_hooked()
		return


	var flock = get_flock()



	# 1. PANIC


	if should_panic(flock):
		current_state = FishState.PANIC
		do_panic(flock)
		return


	# 2. SCHOOLING


	if should_school(flock):
		current_state = FishState.SCHOOLING
		do_schooling(flock)
		return


	# 3. CHASE FOOD


	if should_chase_food():
		current_state = FishState.CHASE_FOOD
		do_chase_food()
		return


	
	# 4. HOOK INTERACTION


	if should_interact_with_hook():
		do_hook_interaction()
		return


	
	# DEFAULT
	

	current_state = FishState.SWIMMING
	do_normal_swimming()



# BEHAVIOR TREE: PANIC


func should_panic(flock: Array) -> bool:

	# Hook moving too much causes panic.
	if bobber and is_hook_moving_too_much():
		return true

	# Check for nearby hooked fish.
	for fish in flock:
		if fish.is_lured:
			var distance = global_position.distance_to(fish.global_position)

			if distance <= panic_distance:
				return true

	# Check for bigger fish nearby.
	for fish in flock:
		var distance = global_position.distance_to(fish.global_position)

		if distance <= bigger_fish_distance:

			var my_size = get_fish_size(self)
			var other_size = get_fish_size(fish)

			if other_size > my_size:
				return true

	return false


func do_panic(flock: Array) -> void:

	var escape_vector = Vector2.ZERO

	
	# Escape from hooked fish
	

	for fish in flock:

		if fish.is_lured:
			var distance = global_position.distance_to(fish.global_position)

			if distance > 0 and distance < panic_distance:
				escape_vector += fish.global_position.direction_to(global_position)


	
	# Escape from bigger fish
	

	for fish in flock:

		var distance = global_position.distance_to(fish.global_position)

		if distance > 0 and distance < bigger_fish_distance:

			if get_fish_size(fish) > get_fish_size(self):
				escape_vector += fish.global_position.direction_to(global_position)


	
	# Escape from hook
	

	if bobber and is_hook_moving_too_much():

		escape_vector += bobber.global_position.direction_to(global_position)


	
	# Apply escape movement
	

	if escape_vector.length() > 0:

		escape_vector = escape_vector.normalized()

		var desired_velocity = escape_vector * max_speed
		var steering = desired_velocity - linear_velocity

		steering = steering.limit_length(max_force)

		apply_central_force(steering * dna["skittishness"])

		face_velocity()

	else:
		do_normal_swimming()



# BEHAVIOR TREE: SCHOOLING


func should_school(flock: Array) -> bool:

	if flock.size() < minimum_school_size:
		return false

	# Some fish may naturally be more solitary.
	if randf() > dna["flock_chance"]:
		return false

	return true


func do_schooling(flock: Array) -> void:

	var sep_force = calculate_separation(flock) * separation_weight
	var ali_force = calculate_alignment(flock) * alignment_weight
	var coh_force = calculate_cohesion(flock) * cohesion_weight

	var total_steering = sep_force + ali_force + coh_force

	total_steering = total_steering.limit_length(max_force)

	apply_central_force(total_steering)

	face_velocity()



# BEHAVIOR TREE: CHASE FOOD


func should_chase_food() -> bool:

	if not is_hungry:
		return false

	var food = find_nearest_food()

	if food == null:
		return false

	var distance = global_position.distance_to(food.global_position)

	if distance <= food_radius:
		return true

	return false


func do_chase_food() -> void:

	var food = find_nearest_food()

	if food == null:
		return


	
	# Check whether fish can actually see the food.

	# For now this uses distance. You can replace this with a raycast later if you want line-of-sight. idk how to raycast on godot :p
	

	var direction = global_position.direction_to(food.global_position)

	var desired_velocity = direction * speed

	var steering = (desired_velocity - linear_velocity)
	steering = steering.limit_length(max_force)

	apply_central_force(steering * seek_target_weight)

	face_velocity()



# FOOD SEARCH


func find_nearest_food() -> Node2D:

	var food_nodes = get_tree().get_nodes_in_group("food")

	var closest_food: Node2D = null
	var closest_distance = food_radius

	for food in food_nodes:

		if not is_instance_valid(food):
			continue

		if not food is Node2D:
			continue

		var distance = global_position.distance_to(food.global_position)

		if distance < closest_distance:
			closest_distance = distance
			closest_food = food

	return closest_food


# BEHAVIOR TREE: HOOK INTERACTION


func should_interact_with_hook() -> bool:

	if bobber == null:
		return false

	var distance = global_position.distance_to(bobber.global_position)

	return distance <= lure_radius


func do_hook_interaction() -> void:

	
	# If the fish is already approaching the hook, continue
	# doing that behavior instead of choosing a new random
	# behavior every frame.
	

	if current_state == FishState.HOOK_APPROACH:

		do_approach_hook()
		return


	
	# If the fish is currently faking out, continue fake out.
	

	if current_state == FishState.HOOK_FAKE_OUT:

		do_fake_out()
		return


	
	# Choose a random hook behavior.
	#
	# Selector:
	#   Fake Out
	#   Ignore
	#   Go for Hook
	#
	# School memory / bait genes only nudge these existing chances
	# so repeating the same player tactic is less likely to get a bite.
	

	var fake = fake_out_chance
	var ignore = ignore_hook_chance

	if genetics != null and bobber != null and bobber.has_method("get_current_tactic"):
		var suspicion = genetics.get_suspicion(bobber.get_current_tactic())
		var bait = bobber.current_bait if "current_bait" in bobber else "l_jig"
		var bait_pref = float(dna.get(bait, 1.0))
		fake += suspicion * 0.25
		ignore += suspicion * 0.35 + maxf(0.0, 1.0 - bait_pref) * 0.2

	var roll = randf()

	if roll < fake:
		current_state = FishState.HOOK_FAKE_OUT
		fake_out_timer = fake_out_time
		do_fake_out()

	elif roll < fake + ignore:
		current_state = FishState.HOOK_IGNORE
		do_ignore_hook()

	else:
		current_state = FishState.HOOK_APPROACH
		do_approach_hook()



# HOOK: FAKE OUT


func do_fake_out() -> void:

	if bobber == null:
		current_state = FishState.SWIMMING
		return

	fake_out_timer -= get_physics_process_delta_time()

	# Move toward the hook but do not actually bite.
	var direction = global_position.direction_to(bobber.global_position)

	var desired_velocity = direction * speed * 0.75

	var steering = desired_velocity - linear_velocity
	steering = steering.limit_length(max_force)

	apply_central_force(steering)

	face_velocity()


	if fake_out_timer <= 0:
		# Fake out is complete.
		current_state = FishState.SWIMMING
		hook_behavior_chosen = false



# HOOK: IGNORE


func do_ignore_hook() -> void:

	# Simply swim past the hook.
	do_normal_swimming()

	# Allow the fish to make another hook decision after
	# leaving the area.
	if bobber:

		var distance = global_position.distance_to(bobber.global_position)

		if distance > lure_radius:
			current_state = FishState.SWIMMING
			hook_behavior_chosen = false



# HOOK: APPROACH


func do_approach_hook() -> void:

	if bobber == null:
		current_state = FishState.SWIMMING
		return



	if is_hook_moving_too_much():

		current_state = FishState.HOOK_PANIC
		do_hook_panic()
		return


	
	# Approach hook.


	var distance = global_position.distance_to(bobber.global_position)

	if distance > 25.0:

		var direction = global_position.direction_to(bobber.global_position)

		var desired_velocity = direction * speed

		var steering = desired_velocity - linear_velocity
		steering = steering.limit_length(max_force)

		apply_central_force(steering * seek_target_weight)

		face_velocity()

	else:

		# Fish has reached the hook.
		do_bite()



# HOOK: PANIC


func do_hook_panic() -> void:

	if bobber == null:
		current_state = FishState.PANIC
		return

	var escape_direction = bobber.global_position.direction_to(global_position)

	var desired_velocity = escape_direction * max_speed

	var steering = desired_velocity - linear_velocity
	steering = steering.limit_length(max_force)

	apply_central_force(steering * dna["skittishness"])

	face_velocity()

	# Once the fish gets far enough away, return to normal.
	if global_position.distance_to(bobber.global_position) > lure_radius:

		current_state = FishState.SWIMMING
		hook_behavior_chosen = false



# HOOK: BITE


func do_bite() -> void:
	if bobber == null or not bobber.has_method("hook_fish"):
		return
	
	if not bobber.hook_fish(self):
		current_state = FishState.SWIMMING
		hook_behavior_chosen = false
		return

	print("Fish bit the hook!")

	emit_signal("bite_requested", self)

	# Let the fishing system know this fish is hooked.
	is_lured = true

	# Stop the fish briefly.
	linear_velocity *= 0.25

	current_state = FishState.HOOKED
	hook_behavior_chosen = false
	is_struggling = false
	struggle_timer = randf_range(struggle_min_interval, struggle_max_interval)


func do_hooked() -> void:
	if bobber == null:
		escape_hook()
		return
	
	var delta = get_physics_process_delta_time()
	
	struggle_timer -= delta
	
	if struggle_timer <= 0.0:
		
		if is_struggling:
			is_struggling = false
			struggle_timer = randf_range(struggle_min_interval, struggle_max_interval)
		else:
			is_struggling = true
			struggle_timer = struggle_duration
			
			if bobber.has_method("add_tension"):
				bobber.add_tension(struggle_tension_amount * dna["strength"])
		
	var direction = global_position.direction_to(bobber.global_position)
	
	if is_struggling:
		
		var desired_velocity = -direction * max_speed * dna["strength"]
		
		var steering = (desired_velocity - linear_velocity).limit_length(max_force)
		
		apply_central_force(steering)
	else:
		
		var desired_velocity = direction * hook_pull_strength
		
		var steering = (desired_velocity - linear_velocity).limit_length(max_force * 0.6)

		apply_central_force(steering)
		
	face_velocity()
	
func escape_hook() -> void:
	is_lured = false
	is_struggling = false
	hook_behavior_chosen = false
	escape_count += 1

	if genetics != null:
		genetics.record_survivor(dna, get_fitness())
		if bobber != null and bobber.has_method("get_current_tactic"):
			genetics.record_near_miss(bobber.get_current_tactic())
	
	current_state = FishState.PANIC


func on_caught() -> Dictionary:
	if genetics != null:
		var tactic = "still"
		if bobber != null and bobber.has_method("get_current_tactic"):
			tactic = bobber.get_current_tactic()
		genetics.record_catch(dna, get_fitness(), tactic)

	var caught_dna: Dictionary = dna.duplicate(true)
	queue_free()
	return caught_dna

# HOOK MOVEMENT DETECTION

func update_bobber_velocity(delta: float) -> void:

	if bobber == null:
		return

	if delta <= 0:
		return

	var current_position = bobber.global_position

	bobber_velocity = (current_position - previous_bobber_position) / delta

	previous_bobber_position = current_position


func is_hook_moving_too_much() -> bool:

	if bobber == null:
		return false

	return bobber_velocity.length() >= panic_hook_speed



# NORMAL SWIMMING


func do_normal_swimming() -> void:

	var desired_velocity = Vector2(max_speed, 0).rotated(rotation)

	var steering = (desired_velocity - linear_velocity)
	steering = steering.limit_length(max_force * 0.5)

	apply_central_force(steering)

	face_velocity()



# FLOCKING


func get_flock() -> Array:

	var list = []

	for body in flock_area.get_overlapping_bodies():

		if body != self and body.is_in_group("living_fish"):
			list.append(body)

	return list



# Separation


func calculate_separation(neighbors: Array) -> Vector2:

	var steer = Vector2.ZERO
	var count = 0

	for other in neighbors:

		var d = global_position.distance_to(other.global_position)

		if d > 0 and d < 50.0:

			var diff = global_position - other.global_position

			steer += diff.normalized() / d

			count += 1

	if count > 0:
		steer /= count

	if steer.length() > 0:

		steer = (steer.normalized() * max_speed) - linear_velocity

	return steer.limit_length(max_force)



# Alignment


func calculate_alignment(neighbors: Array) -> Vector2:

	var avg_velocity = Vector2.ZERO

	if neighbors.size() == 0:
		return Vector2.ZERO

	for other in neighbors:
		avg_velocity += other.linear_velocity

	avg_velocity /= neighbors.size()

	if avg_velocity.length() > 0:

		var steer = (avg_velocity.normalized() * max_speed) - linear_velocity

		return steer.limit_length(max_force)

	return Vector2.ZERO



# Cohesion


func calculate_cohesion(neighbors: Array) -> Vector2:

	var center_of_mass = Vector2.ZERO

	if neighbors.size() == 0:
		return Vector2.ZERO

	for other in neighbors:
		center_of_mass += other.global_position

	center_of_mass /= neighbors.size()

	var desired = global_position.direction_to(center_of_mass) * max_speed

	var steer = desired - linear_velocity

	return steer.limit_length(max_force)



# HELPERS


func face_velocity() -> void:

	if linear_velocity.length() > 10.0:
		rotation = linear_velocity.angle()


func get_fish_size(fish: Node) -> float:

	# First try the DNA value.
	if "dna" in fish:
		if fish.dna.has("size"):
			return fish.dna["size"]

	# Otherwise use the node's scale.
	if fish is Node2D:
		return fish.scale.length()

	return 1.0



# LURE AREA


func _on_lure_area_entered(area: Area2D) -> void:

	if area.is_in_group("bobber"):

		if randf() <= lure_chance:

			is_lured = true

			print("Fish lured!")

		else:

			is_lured = false


func _on_lure_area_exited(area: Area2D) -> void:

	if area.is_in_group("bobber"):

		is_lured = false


func _on_lure_area_body_entered(_body: Node2D) -> void:
	pass


func _on_lure_area_body_exited(_body: Node2D) -> void:
	pass



# DESPAWN


func _on_visible_on_screen_notifier_2d_screen_exited() -> void:
	if genetics != null and current_state != FishState.HOOKED:
		genetics.record_survivor(dna, get_fitness())
	queue_free()

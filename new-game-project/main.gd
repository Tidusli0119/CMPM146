extends Node

@export var fish_scene: PackedScene
var score

const FishGeneticsScript = preload("res://fish_genetics.gd")
var genetics = null

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	genetics = FishGeneticsScript.new(self)
	new_game()


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if genetics != null:
		genetics.update(delta)

# Called when a fish hits a player
func _on_player_hit() -> void:
	score += 1

func new_game():
	score = 0
	$Player.start($StartPosition.position)
	$StartTimer.start()

# Timer to spawn fish
func _on_fish_timer_timeout() -> void:
	# Create a new instance of the Mob scene.
	var fish = fish_scene.instantiate()

	# Choose a random location on Path2D.
	var fish_spawn_location = $FishPath/FishSpawnLocation
	fish_spawn_location.progress_ratio = randf()

	# Set the mob's position to the random location.
	fish.position = fish_spawn_location.position

	# Genetic algorithm step:
	#   selection  -> pick two parents from survivors / the gene pool
	#   crossover  -> mix their behavior weights
	#   mutation   -> nudge a few genes so the school does not converge
	#                 on one boring strategy
	# The child DNA is applied before add_child so _ready() can copy the
	# weights onto speed, lure radius, flocking, etc.
	if genetics != null:
		fish.genetics = genetics
		fish.apply_genome(genetics.create_offspring())

	# Spawn the mob by adding it to the Main scene.
	add_child(fish)


func _on_score_timer_timeout() -> void:
	score -= 1

func _on_start_timer_timeout() -> void:
	$FishTimer.start()
	$ScoreTimer.start()

extends CanvasLayer

signal start_game

@onready var tension_bar: ProgressBar = $tension_bar
var player: Node = null


func _ready() -> void:
	player = get_tree().get_first_node_in_group("bobber")
	tension_bar.max_value = 100
	tension_bar.value = 0


func _process(delta: float) -> void:
	if player:
		tension_bar.value = player.tension

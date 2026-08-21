extends RefCounted
class_name FishGenetics

# How many fish we spawn before calling it a new generation.
const FISH_PER_GENERATION: int = 10

# Chance each gene mutates when a child is created.
const MUTATION_RATE: float = 0.18

# How much a mutation can change a gene.
const MUTATION_STRENGTH: float = 0.18

# Tournament size for parent selection. 3 is small enough to keep variety
# but still prefers fitter fish.
const TOURNAMENT_SIZE: int = 3

# Cap on remembered genomes so the pool does not grow forever.
const MAX_GENE_POOL: int = 40

# How fast school suspicion fades. Spam = bad, intentional clicks = good
const MEMORY_DECAY_RATE: float = 0.04

# How much a catch raises suspicion for the same tactic.
const CATCH_SUSPICION_GAIN: float = 0.22

# How much an escape raises suspicion (weaker than a catch,
# but the school still remembers the interaction).
const NEAR_MISS_SUSPICION_GAIN: float = 0.08

# Default DNA used for generation 0
const DEFAULT_DNA: Dictionary = {
	"speed": 150.0,
	"lure_chance": 0.35,
	"lure_radius": 220.0,
	"size": 1.0,
	"strength": 1.0,
	"skittishness": 1.0,
	"flock_chance": 0.85,
	"separation_weight": 1.5,
	"alignment_weight": 1.0,
	"cohesion_weight": 1.0,
	"fake_out_chance": 0.35,
	"l_crackbait": 1.0,
	"l_spinerbait": 1.0,
	"l_spoon": 1.0,
	"l_jig": 1.0,
	"l_topwater": 1.0
}

# Min / max for each gene so mutation cannot have non-usable variables
const GENE_RANGES: Dictionary = {
	"speed": Vector2(80.0, 260.0),
	"lure_chance": Vector2(0.08, 0.85),
	"lure_radius": Vector2(90.0, 380.0),
	"size": Vector2(0.65, 1.55),
	"strength": Vector2(0.40, 2.20),
	"skittishness": Vector2(0.40, 2.40),
	"flock_chance": Vector2(0.15, 1.00),
	"separation_weight": Vector2(0.40, 3.00),
	"alignment_weight": Vector2(0.20, 2.40),
	"cohesion_weight": Vector2(0.20, 2.40),
	"fake_out_chance": Vector2(0.05, 0.80),
	"l_crackbait": Vector2(0.10, 2.00),
	"l_spinerbait": Vector2(0.10, 2.00),
	"l_spoon": Vector2(0.10, 2.00),
	"l_jig": Vector2(0.10, 2.00),
	"l_topwater": Vector2(0.10, 2.00)
}


# gene_pool entries look like: { "dna": Dictionary, "fitness": float }
var gene_pool: Array = []

# tactic string -> suspicion in [0, 1]
# Example keys: "still", "drag", "reel_spam"
var school_memory: Dictionary = {}

var generation: int = 0
var spawn_count: int = 0

# Main passes this so we can also use living fish as parents.
var world: Node = null
var last_update_sec: float = 0.0


func _init(world_node: Node = null) -> void:
	world = world_node
	last_update_sec = Time.get_ticks_msec() / 1000.0


func update(delta: float) -> void:
	last_update_sec = Time.get_ticks_msec() / 1000.0
	_apply_memory_decay(delta)


func _decay_memory() -> void:
	var now_sec: float = Time.get_ticks_msec() / 1000.0
	var delta: float = now_sec - last_update_sec
	last_update_sec = now_sec
	_apply_memory_decay(delta)


func _apply_memory_decay(delta: float) -> void:
	if delta <= 0.0:
		return

	var keys = school_memory.keys()
	for tactic in keys:
		school_memory[tactic] = maxf(0.0, school_memory[tactic] - MEMORY_DECAY_RATE * delta)
		if school_memory[tactic] <= 0.001:
			school_memory.erase(tactic)


# Spawning

func create_offspring() -> Dictionary:
	_decay_memory()
	spawn_count += 1
	if spawn_count > 0 and spawn_count % FISH_PER_GENERATION == 0:
		generation += 1
		print("Fish generation ", generation, "  pool size ", gene_pool.size())

	var parents = _collect_parent_candidates()

	# Generation 0 (or a tiny pool) just randomizes DNA. Otherwise we do
	# selection -> crossover -> mutation.
	if parents.size() < 2:
		return _random_dna()

	var mom = _tournament_select(parents)
	var dad = _tournament_select(parents)
	var child = _crossover(mom, dad)
	child = _mutate(child)
	return child


# Memory events

# Fish that live a long time or snap the line are "fit". We keep their DNA
# around so later spawns can inherit those survival traits.
func record_survivor(dna: Dictionary, fitness: float) -> void:
	_decay_memory()
	_store_genome(dna, fitness)


# Getting caught still records the genome but with a much lower fitness, 
# and it teaches the school that the tactic is dangerous.
func record_catch(dna: Dictionary, fitness: float, tactic: String) -> void:
	_decay_memory()
	_store_genome(dna, fitness * 0.25)
	_raise_suspicion(tactic, CATCH_SUSPICION_GAIN)
	print("Caught using ", tactic, "  suspicion=", snapped(get_suspicion(tactic), 0.01))


# Fake-outs / ignores / hook panics.
func record_near_miss(tactic: String) -> void:
	_decay_memory()
	_raise_suspicion(tactic, NEAR_MISS_SUSPICION_GAIN)


func get_suspicion(tactic: String) -> float:
	_decay_memory()
	return clampf(float(school_memory.get(tactic, 0.0)), 0.0, 1.0)


# Bait-only suspicion: even if the player changes reel style, a bait they
# have been spamming is still a little less effective.
func get_bait_suspicion(bait_gene: String) -> float:
	var total := 0.0
	var count := 0
	for tactic in school_memory.keys():
		if String(tactic).ends_with(":" + bait_gene):
			total += school_memory[tactic]
			count += 1
	if count == 0:
		return 0.0
	return clampf(total / float(count), 0.0, 1.0)


# GA internals

func _collect_parent_candidates() -> Array:
	var candidates: Array = gene_pool.duplicate()

	# A fish that is currently dodging the hook can still pass those 
	# weights on before it even despawns.
	if world != null:
		for fish in world.get_tree().get_nodes_in_group("living_fish"):
			if not is_instance_valid(fish):
				continue
			if not ("dna" in fish):
				continue
			candidates.append({
				"dna": fish.dna.duplicate(true),
				"fitness": fish.get_fitness()
			})

	return candidates


func _tournament_select(candidates: Array) -> Dictionary:
	var best: Dictionary = candidates.pick_random()
	var rounds = mini(TOURNAMENT_SIZE, candidates.size())

	for i in range(rounds - 1):
		var challenger: Dictionary = candidates.pick_random()
		if float(challenger.get("fitness", 0.0)) > float(best.get("fitness", 0.0)):
			best = challenger

	return best.get("dna", _random_dna())


# Uniform crossover: each gene independently comes from mom or dad.
func _crossover(mom: Dictionary, dad: Dictionary) -> Dictionary:
	var child: Dictionary = {}
	for gene_name in DEFAULT_DNA.keys():
		var from_mom = mom.get(gene_name, DEFAULT_DNA[gene_name])
		var from_dad = dad.get(gene_name, DEFAULT_DNA[gene_name])
		if randf() < 0.5:
			child[gene_name] = from_mom
		else:
			child[gene_name] = from_dad
	return child


func _mutate(dna: Dictionary) -> Dictionary:
	var child: Dictionary = dna.duplicate(true)

	for gene_name in child.keys():
		if randf() > MUTATION_RATE:
			continue
		if not GENE_RANGES.has(gene_name):
			continue

		var limits: Vector2 = GENE_RANGES[gene_name]
		var span: float = limits.y - limits.x
		# randfn for a bell curved offset
		var offset: float = randfn(0.0, MUTATION_STRENGTH) * span
		child[gene_name] = clampf(float(child[gene_name]) + offset, limits.x, limits.y)

	return child


func _random_dna() -> Dictionary:
	var dna: Dictionary = {}
	for gene_name in DEFAULT_DNA.keys():
		var limits: Vector2 = GENE_RANGES[gene_name]
		dna[gene_name] = randf_range(limits.x, limits.y)
	return dna


func _store_genome(dna: Dictionary, fitness: float) -> void:
	# Fish that spawn on the path edge can leave the screen instantly.
	# Those 0-second lives should not crowd out real survivors.
	if fitness < 0.5:
		return

	gene_pool.append({
		"dna": dna.duplicate(true),
		"fitness": fitness
	})

	# Keep the pool sorted so dropping the worst is cheaper
	gene_pool.sort_custom(func(a, b): return float(a["fitness"]) > float(b["fitness"]))
	if gene_pool.size() > MAX_GENE_POOL:
		gene_pool.resize(MAX_GENE_POOL)


func _raise_suspicion(tactic: String, amount: float) -> void:
	if tactic == "":
		return
	var current: float = float(school_memory.get(tactic, 0.0))
	school_memory[tactic] = clampf(current + amount, 0.0, 1.0)

class_name GrowthMap
extends Node
## Where the growths are, read from the visible meshes under the Takeover: which parts of the
## floor they cover (footsteps ask) and places on them for squelches to come from. It follows
## the meshes themselves, so rebuilding art_src/growth.py's output needs nothing here.

const CELL := 0.1
## The floor's corner and its size in cells.
const ORIGIN := Vector2(-10, -8)
const SIZE := Vector2i(200, 160)
## Tissue higher than this is something to walk round, lower than MIN_Y is under the concrete.
const MAX_Y := 0.35
const MIN_Y := 0.004
const FOOT := 0.25
## Beyond this line is the tunnel behind the middle mouth (Throat), which is flesh all through.
const BACK_WALL := -8.0
const SPOTS_PER_MESH := 12

static var current: GrowthMap

var takeover: Node
var stage := 0
## Points on the growths, and one byte per floor cell.
var spots := PackedVector3Array()
var _floor := PackedByteArray()
var _seen := {}
var _tasks: Array[int] = []


func _init(p_takeover: Node = null) -> void:
	takeover = p_takeover
	_floor.resize(SIZE.x * SIZE.y)


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	for id in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
	if current == self:
		current = null


## One new mesh a frame: reading it back is quick, and the counting happens on a worker thread.
func _process(_delta: float) -> void:
	if not _tasks.is_empty() and WorkerThreadPool.is_task_completed(_tasks[0]):
		WorkerThreadPool.wait_for_task_completion(_tasks.pop_front())
	if not is_instance_valid(takeover) or takeover.stage == stage:
		return
	for mesh in takeover.get_child(0).get_children():
		if mesh is MeshInstance3D and mesh.visible and not _seen.has(mesh):
			_seen[mesh] = true
			for s in mesh.mesh.get_surface_count():
				var data: Array = mesh.mesh.surface_get_arrays(s)
				_tasks.append(WorkerThreadPool.add_task(_scan.bind(data[Mesh.ARRAY_VERTEX], data[Mesh.ARRAY_INDEX])))
			return
	stage = takeover.stage


## True once every visible growth has been counted.
func is_ready() -> bool:
	return _tasks.is_empty() and (not is_instance_valid(takeover) or takeover.stage == stage)


func _scan(verts: PackedVector3Array, index: PackedInt32Array) -> void:
	var places := PackedVector3Array()
	for i in SPOTS_PER_MESH:
		places.append(verts[randi() % verts.size()])
	var cells := {}
	for i in range(0, index.size(), 3):
		var a := verts[index[i]]
		var b := verts[index[i + 1]]
		var c := verts[index[i + 2]]
		var mid := (a + b + c) / 3.0
		if mid.y < MIN_Y or mid.y > MAX_Y:
			continue
		var normal := (b - a).cross(c - a)
		if absf(normal.y) < 0.4 * normal.length():
			continue
		var n := clampi(ceili(sqrt(maxf((b - a).length_squared(), maxf((c - a).length_squared(), (c - b).length_squared()))) / CELL), 1, 40)
		for u in n + 1:
			for v in n + 1 - u:
				var p := a + (b - a) * (float(u) / n) + (c - a) * (float(v) / n)
				var x := int((p.x - ORIGIN.x) / CELL)
				var z := int((p.z - ORIGIN.y) / CELL)
				if x >= 0 and z >= 0 and x < SIZE.x and z < SIZE.y:
					cells[z * SIZE.x + x] = true
	_add.call_deferred(places, cells.keys())


func _add(places: PackedVector3Array, cells: Array) -> void:
	spots.append_array(places)
	for i in cells:
		_floor[i] = 1


## How much of the ground under a foot at `pos` is growth, 0 to 1.
static func wetness(pos: Vector3) -> float:
	if pos.z < BACK_WALL:
		return 1.0
	if current == null or not is_instance_valid(current):
		return 0.0
	var reach := int(FOOT / CELL)
	var cx := int((pos.x - ORIGIN.x) / CELL)
	var cz := int((pos.z - ORIGIN.y) / CELL)
	var hit := 0
	var all := 0
	for z in range(maxi(cz - reach, 0), mini(cz + reach + 1, SIZE.y)):
		for x in range(maxi(cx - reach, 0), mini(cx + reach + 1, SIZE.x)):
			all += 1
			hit += current._floor[z * SIZE.x + x]
	return clampf(1.5 * hit / all, 0.0, 1.0) if all else 0.0


## How deep the floor's growth has become: 0 for the first veins, 1 for the finished carpet.
static func depth(pos: Vector3) -> float:
	if pos.z < BACK_WALL:
		return 1.0
	return clampf((current.stage - 3) / 5.0, 0.0, 1.0) if is_instance_valid(current) else 0.0

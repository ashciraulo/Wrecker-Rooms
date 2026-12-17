class_name ShowroomPhone
extends Node3D
## A desk phone in a Showroom office, with a little desk lamp that blinks while it rings.
## PhoneRule rings one (ring()); the player answers it with E. A phone that isn't ringing
## gives a dial tone, and sometimes breathing.

signal answered(phone: ShowroomPhone)

var cell := Vector2i.ZERO
var mats := {}
var ringing := false
var _ring_t := 0.0
var _player: AudioStreamPlayer3D
var _lamp: OmniLight3D
var _lamp_mesh: MeshInstance3D
var _lamp_on: Material
var _lamp_off: Material
var _handset: MeshInstance3D


func _ready() -> void:
	var dark: Material = mats.get("phone", Art.surface("plastic_dark"))
	var base := Art.solid(self, Vector3(0, 0.04, 0), Vector3(0.22, 0.08, 0.18), dark)
	base.set_meta(&"interact_target", self)
	_handset = Art.box(self, Vector3(0, 0.1, 0), Vector3(0.24, 0.05, 0.06), dark)
	Art.box(self, Vector3(0.02, 0.085, 0.05), Vector3(0.1, 0.01, 0.06), Greybox.mat(Color(0.75, 0.72, 0.66), 0.0, false))
	# The lamp: a stalk and a shade, and a red light on the phone itself.
	Art.cylinder(self, Vector3(-0.3, 0.22, -0.1), 0.012, 0.44, Art.surface("steel"), 5)
	_lamp_off = Greybox.mat(Color(0.35, 0.3, 0.18), 0.0, false)
	_lamp_on = Greybox.mat(Color(1.0, 0.85, 0.4), 4.0, false)
	_lamp_mesh = Art.cylinder(self, Vector3(-0.3, 0.44, -0.04), 0.1, 0.12, _lamp_off, 8, Vector3.ZERO, 0.04)
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(-0.3, 0.38, 0.0)
	_lamp.light_color = Color(1.0, 0.8, 0.45)
	_lamp.light_energy = 0.0
	_lamp.omni_range = 3.0
	add_child(_lamp)
	_player = AudioStreamPlayer3D.new()
	_player.name = "Ring"
	_player.stream = PhoneSounds.ring()
	_player.unit_size = 6.0
	_player.max_distance = 60.0
	_player.bus = &"SFX"
	add_child(_player)


## Starts ringing. `loudness` 0..1 grows as the window runs out (set_loudness).
func ring() -> void:
	ringing = true
	_ring_t = 0.0
	_player.volume_db = -4.0
	if not _player.playing:
		_player.play()


func set_loudness(t: float) -> void:
	_player.volume_db = lerpf(-4.0, 6.0, clampf(t, 0.0, 1.0))
	_player.pitch_scale = lerpf(1.0, 1.08, clampf(t, 0.0, 1.0))


func stop() -> void:
	ringing = false
	_player.stop()
	_set_lamp(false)


func _process(delta: float) -> void:
	if not ringing:
		return
	_ring_t += delta
	_set_lamp(fmod(_ring_t, 0.5) < 0.25)
	_handset.position.y = 0.1 + (0.004 if fmod(_ring_t, 0.06) < 0.03 and fmod(_ring_t, 6.0) < 2.0 else 0.0)


func _set_lamp(on: bool) -> void:
	_lamp.light_energy = 1.6 if on else 0.0
	_lamp_mesh.material_override = _lamp_on if on else _lamp_off


func get_prompt(_player_node) -> String:
	return "[E] Answer the phone" if ringing else "[E] Pick up"


func interact(_player_node) -> void:
	if ringing:
		stop()
		Sfx.play_3d(&"clink", global_position, -6.0, 0.6)
		answered.emit(self)
		return
	HorrorSounds.play(&"dial_tone", global_position, -12.0)

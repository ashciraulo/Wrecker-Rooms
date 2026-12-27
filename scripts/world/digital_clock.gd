extends Node3D

# Segment order across the top, clockwise around the edge, then the centre bar.
const DIGITS := [63,6,91,79,102,109,125,7,127,111]
var text := "7:58":
	set(value):
		text = value
		if is_node_ready():
			_refresh()

var bars: Array[MeshInstance3D] = []
var dots: Array[MeshInstance3D] = []
var lit := Greybox.mat(Color("ff3818"),2.1,false)
var dark := Greybox.mat(Color("38100c"),0,false)

func _ready() -> void:
	Art.box(self,Vector3.ZERO,Vector3(1.89,.69,.18),Art.surface("steel_dark"))
	Art.box(self,Vector3(0,0,.095),Vector3(1.78,.59,.03),Greybox.mat(Color("100605"),0,false))
	for x in [-.874,.874]:
		for y in [-.26,.26]:
			Art.box(self,Vector3(x,y,.115),Vector3(.029,.029,.014),Art.surface("steel"))
	for x in [-.618,-.258,.258,.618]:
		for v in [Vector2(0,2),Vector2(1,1),Vector2(1,-1),Vector2(0,-2),Vector2(-1,-1),Vector2(-1,1),Vector2.ZERO]:
			var size := Vector3(.21,.044,.01) if v.x==0 else Vector3(.047,.172,.01)
			bars.append(Art.box(self,Vector3(x+v.x*.126,v.y*.106,.12),size,dark))
	for y in [-.089,.089]:
		dots.append(Art.box(self,Vector3(0,y,.12),Vector3(.058,.058,.01),lit))
	_refresh()
	var pulse := create_tween().set_loops()
	pulse.tween_interval(.65)
	pulse.tween_callback(_colon.bind(false))
	pulse.tween_interval(.35)
	pulse.tween_callback(_colon.bind(true))

func _colon(on: bool) -> void:
	for dot in dots:
		dot.material_override = lit if on else dark

func _refresh() -> void:
	var digits := text.replace(":","").pad_zeros(4)
	for i in bars.size():
		var mask: int = DIGITS[int(digits[i/7])]
		bars[i].material_override = lit if mask & (1 << (i%7)) else dark

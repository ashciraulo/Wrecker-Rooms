extends Control
## Enamel badge and a bank of spring-loaded selector keys, in viewport pixels.
const INK := Color("221e19")
const PAINT := Color("e5ce99")
const EDGE := Color("827d61")
const ORANGE := Color("e66922")

static func face(weight: float, width := 1., shear := 0., tracking := 0) -> FontVariation:
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = weight
	font.variation_transform = Transform2D(Vector2(width,0), Vector2(shear,1), Vector2.ZERO)
	font.spacing_glyph = tracking
	return font


func _draw() -> void:
	# Rolled edges, rubber seal, recessed front and chipped rim.
	for i in 9:
		_plate(Rect2(3+i,5+i,300,414), 12, Color("07040326"))
	_plate(Rect2(0,0,300,414),12,Color("120f0b"))
	_plate(Rect2(2,2,296,407),11,EDGE)
	_plate(Rect2(3,4,292,404),9,Color("28332e"))
	_plate(Rect2(6,6,286,396),8,Color("4b5850"))
	_plate(Rect2(10,11,278,389),6,Color("34433e"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 6271
	for i in 500:
		var x := rng.randf_range(9,291)
		var y := rng.randf_range(6,402)
		draw_circle(Vector2(x,y),rng.randf_range(.5,11),Color("13090412"))
	for y in [18,390]:
		for x in [18,280]:
			_screw(Vector2(x,y),rng.randf_range(-PI,PI))
	# Cast winged bearing with a single eye inside the races.
	var hub := Vector2(150,48)
	for sign_x: int in [-1,1]:
		for j in 4:
			var a := 24*sign_x
			var b := (87-12*j)*sign_x
			var y := -16+j*8
			draw_colored_polygon(PackedVector2Array([hub+Vector2(a,y),hub+Vector2(b,y),
					hub+Vector2(b-9*sign_x,y+6),hub+Vector2(a,y+6)]),PAINT)
	for i in 14:
		draw_set_transform(hub,TAU*i/14.)
		draw_rect(Rect2(-3,-27,6,7),PAINT)
	draw_set_transform(Vector2.ZERO)
	draw_circle(hub,23,PAINT)
	draw_circle(hub,20,INK)
	draw_circle(hub,17,ORANGE)
	draw_colored_polygon(PackedVector2Array([hub+Vector2(-16,0),hub+Vector2(0,-10),
			hub+Vector2(16,0),hub+Vector2(0,10)]),PAINT)
	draw_circle(hub,8,INK)
	draw_rect(Rect2(149,42,2,12),ORANGE)
	# Fit the wordmark by measuring the actual glyphs.
	_word("ELDRITCH",face(1.7,.76),64,132,PAINT)
	_word("ENGINE CO.",face(1.,1.,0.,4),22,164,PAINT)
	for x in [25,244]:
		for y in [151,158]:
			draw_rect(Rect2(x,y,31,4),ORANGE)
	_plate(Rect2(21,185,258,176),5,EDGE)
	_plate(Rect2(21,184,258,175),5,Color("111512"))
	_plate(Rect2(24,188,252,169),3,Color("21251e"))
	for i in 16:
		var x := 48+i*13
		draw_rect(Rect2(x,375,7,17),EDGE)
		draw_rect(Rect2(x,374,7,17),INK)
		draw_rect(Rect2(x,374,7,9),Color("0a0c0a"))
	for i in 1600:
		var x := rng.randi_range(5,293)
		var y := rng.randi_range(6,400)
		draw_rect(Rect2(x,y,rng.randi_range(1,3),1),Color("24140cab"))
	for i in 94:
		var p := Vector2(rng.randi_range(10,280),rng.randi_range(5,400))
		draw_line(p,p+Vector2(rng.randf_range(1,17),rng.randf_range(-4,2)),Color("d5b98a38"))


func _plate(rect: Rect2, bevel: int, color: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(bevel)
	draw_style_box(style,rect)


func _word(text: String, font: Font, height: int, baseline: int, color: Color) -> void:
	var width := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,height).x
	var scale_x := minf(1.,244./width)
	draw_set_transform(Vector2(149,baseline),0,Vector2(scale_x,1))
	for offset in [2,0]:
		draw_string(font,Vector2(-width*.5,offset),text,HORIZONTAL_ALIGNMENT_LEFT,-1,height,INK if offset else color)
	draw_set_transform(Vector2.ZERO)


func _screw(at: Vector2, angle: float) -> void:
	draw_circle(at+Vector2.DOWN,7,INK)
	draw_circle(at,5,EDGE)
	draw_circle(at-Vector2.ONE,4,Color("b6a77f"))
	var slot := Vector2.from_angle(angle)*4
	draw_line(at-slot,at+slot,INK,2)


class Selector extends Button:
	var stamp: Font
	var small: Font
	var counter := ""

	func _draw() -> void:
		var active := has_focus() and not disabled
		var sink := 3 if is_pressed() else 0
		draw_rect(Rect2(0,0,240,48),Color("100f0c"))
		draw_circle(Vector2(22,24),12,Color("645d49"))
		draw_circle(Vector2(22,23),11,Color("0c0c09"))
		if active:
			for radius in [21,17,13]:
				draw_circle(Vector2(22,23),radius,Color("ff600c21"))
		draw_circle(Vector2(22,23),8,Color("ff7015") if active else Color("47251b"))
		draw_circle(Vector2(22,22),5,Color("ffdb63") if active else Color("6b3020"))
		draw_circle(Vector2(20,19),2,Color("fff0c998"))
		draw_set_transform(Vector2(41,3+sink))
		draw_rect(Rect2(0,0,196,42-sink),Color("743915") if active else Color("594d37"))
		draw_rect(Rect2(0,0,196,37),Color("f69732") if active else Color("b9b092"))
		draw_rect(Rect2(0,0,196,2),Color("ffebb99a"))
		draw_rect(Rect2(2,34,192,3),Color("422a1b26"))
		draw_string(stamp,Vector2(13,25),text,HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("746d5c") if disabled else INK)
		if counter != "":
			draw_rect(Rect2(122,7,65,24),INK)
			draw_string(small,Vector2(127,24),counter,HORIZONTAL_ALIGNMENT_LEFT,-1,13,PAINT)
		else:
			for i in 4:
				draw_rect(Rect2(165+5*i,9,2,19),Color("4b32164d"))
				draw_rect(Rect2(167+5*i,9,1,19),Color("fff3ab77"))
		draw_set_transform(Vector2.ZERO)

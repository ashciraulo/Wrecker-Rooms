extends Control
## Ready lamps are cream. A lit arc counts down active boosts.
func _draw() -> void:
	var centre := Vector2(18,18)
	for id in [&"coffee", &"overdrive"]:
		if not GameState.owns(id):
			continue
		var active := GameState.powerup_time.has(id)
		var spent := not GameState.shift_active or GameState.powerups_used.has(id)
		var ink := Color("ffbe45") if active else Color("92928a") if spent else Color("fff2d1")
		draw_circle(centre, 17, Color("12140fea"))
		draw_arc(centre, 15, 0, TAU, 48, Color("777467"), 1)
		if active:
			var portion: float = GameState.powerup_time[id] / GameState.powerup_duration(id)
			draw_arc(centre, 15, -PI/2, TAU*portion-PI/2, 48, ink, 3)
		if id == &"coffee":
			draw_arc(centre+Vector2(5,1), 3.5, -PI/2,PI/2,12,ink,2)
			draw_rect(Rect2(centre+Vector2(-7,-3),Vector2(12,9)),ink)
			draw_line(centre+Vector2(-8,8),centre+Vector2(7,8),ink,2)
			for x in [-4,0,4]:
				draw_line(centre+Vector2(x,-5),centre+Vector2(x+1,-9),ink,1.6)
		else:
			var points := PackedVector2Array()
			for v in [Vector2(1,-10),Vector2(-7,1),Vector2(-1,1),Vector2(-4,11),Vector2(8,-2),Vector2(2,-2),Vector2(6,-10)]:
				points.append(centre+v)
			draw_colored_polygon(points,ink)
		if spent and not active:
			draw_line(centre+Vector2(-10,10),centre+Vector2(10,-10),Color("cf704d"),2)
		centre.x += 40

extends SceneTree
## Bake once with godot --headless --script tools/bake_panels.gd.
## Erosion maps are static so opening the shop costs no noise generation.
var rng := RandomNumberGenerator.new()
var grime := FastNoiseLite.new()

func _initialize() -> void:
	rng.seed = 410
	grime.seed = 214
	grime.frequency = 0.049
	grime.fractal_octaves = 5
	bake("counter",560,373)
	bake("pause",320,362)
	bake("summary",360,270)
	quit()


func bake(file: String, w: int, h: int) -> void:
	var image := Image.create(w,h,false,Image.FORMAT_RGBA8)
	for y in h:
		var row := rng.randf_range(-.018,.018)
		for x in w:
			var edge := mini(mini(x,w-1-x),mini(y,h-1-y))
			var frame := edge < 12
			var plate := y >= 12 and y < 46 and not frame
			var lip := mini(edge-12,mini(y-12,45-y)) if plate else 100
			var dirt := grime.get_noise_2d(x,y)
			var fleck := rng.randf()
			var grain := (fleck-.5) * .16 + row + dirt * .27
			var color := Color(.91,.79,.60,grain*.56) if grain > 0 else Color(.08,.045,.015,-grain)
			if frame:
				var pit := grime.get_noise_2d(x*2.5,y*2.5) + fleck*.35
				var rust := Color("71391d").lerp(Color("d4803d"),fleck)
				var steel := Color("454438").lightened(maxf(0,grain)).darkened(maxf(0,-grain))
				color = steel.lerp(rust,clampf((pit+dirt-.34)*2.8,0,1))
				if edge in [0,10,11]:
					color = color.darkened(.74)
				elif edge in [1,2] or pit > .81:
					color = color.lightened(.2+fleck*.22)
				elif edge > 6:
					color = color.darkened(.23)
			elif plate:
				var chip := dirt + fleck*.48 + maxf(0,1-lip*.25)*.58
				color = Color(.19,.08,.01,clampf(.075-grain*1.6,.0,.37))
				if chip > .89:
					color = Color(.18,.105,.04,.86 if lip < 4 else .44)
				elif chip > .80:
					color = Color(.98,.9,.62,.48)
			elif edge < 19 and fleck > .39:
				color = Color(.13,.05,.01,(19-edge)*.055)
			elif dirt + fleck*.45 > .82:
				color = Color(.41,.21,.085,.42)
			image.set_pixel(x,y,color)
	# Small paired scratches with a light-catching lower edge.
	for i in w / 3:
		var x := rng.randi_range(13,w-14)
		var y := rng.randi_range(13,h-14)
		var slope := rng.randf_range(-.65,.65)
		var strength := rng.randf_range(.06,.27)
		for j in rng.randi_range(3,32):
			var ty := y + roundi(j*slope)
			if x+j >= w-12 or ty <= 12 or ty >= h-13:
				break
			if rng.randf() > .35:
				image.set_pixel(x+j,ty,Color(.05,.025,.01,strength))
				image.set_pixel(x+j,ty+1,Color(.88,.78,.62,strength*.63))
	for cx in [6,w-7]:
		for cy in [6,h/2,h-7]:
			for u in range(-4,5):
				for v in range(-4,5):
					var r := Vector2(u,v).length()
					if r <= 4:
						var metal := Color("918570").lightened(-v*.12)
						if r > 3 or u == v:
							metal = Color("160f0b")
						image.set_pixel(cx+u,cy+v,metal)
	image.save_png("res://assets/ui/"+file+".png")

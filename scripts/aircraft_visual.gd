extends RefCounted
class_name AircraftVisual

# Runtime-generated low-poly aircraft. Forward = -Z, up = +Y.
static func build(spec: PlaneSpec, gear_deployed: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "AircraftModel"
	if spec == null:
		return root
	var n := spec.display_name.to_lower()
	var pattern := _pattern(n)
	var glider := pattern == 5
	var turboprop := pattern == 3
	var business := pattern == 6
	var regional := pattern == 7
	var bush := pattern == 4
	var sport := pattern == 1
	var jet := pattern == 2
	var trainer := pattern == 0
	var scale := clampf(pow(maxf(spec.mass_kg, 200.0) / 1000.0, 0.20), 0.84, 1.55)
	var length := clampf((6.0 + spec.mean_chord_m * 2.8) * scale, 7.0, 18.0)
	var width := clampf((0.72 + sqrt(maxf(spec.mass_kg, 200.0) / 1000.0) * 0.13) * scale, 0.72, 1.75)
	var height := width * (0.40 if (jet or sport) else 0.46)
	var span := clampf(spec.wing_span_m, 7.0, 28.0)
	var chord := clampf(spec.mean_chord_m * 1.30, 0.95, 3.2)
	var wing_y := 0.50 if (trainer or turboprop or bush) else (0.16 if glider else -0.08)
	var sweep := 3.0
	if sport: sweep = 7.0
	elif jet: sweep = 25.0
	elif business: sweep = 29.0
	elif regional: sweep = 19.0
	elif glider: sweep = 1.0
	var colors := _palette(pattern)
	var base: Color = colors.base
	var accent: Color = colors.accent
	var stripe: Color = colors.stripe
	var body_mat := _livery(base, accent, stripe, pattern, false)
	var wing_mat := _livery(base, accent, stripe, pattern, true)
	var accent_mat := _mat(accent, 0.62, 0.08)
	var trim_mat := _mat(stripe, 0.56, 0.12)
	var metal_mat := _mat(Color(0.42, 0.48, 0.53), 0.34, 0.68)
	var dark_mat := _mat(Color(0.035, 0.052, 0.065), 0.58, 0.16)
	var rubber_mat := _mat(Color(0.025, 0.028, 0.032), 0.88, 0.0)
	var hub_mat := _mat(Color(0.66, 0.70, 0.72), 0.30, 0.72)
	var inside_mat := _mat(Color(0.035, 0.052, 0.065), 0.88, 0.02)
	var seat_mat := _mat(Color(0.12, 0.15, 0.17), 0.92, 0.0)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.055, 0.24, 0.34, 0.56)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.metallic = 0.26
	glass_mat.roughness = 0.16
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_fuselage(root, length, width, height, body_mat)
	_cockpit(root, length, width, glass_mat, trim_mat, inside_mat, seat_mat, dark_mat, pattern)

	var semi := span * 0.5
	var tip_chord := chord * 0.70
	var thick := 0.16
	if glider:
		tip_chord = chord * 0.43
		thick = 0.10
	elif bush:
		tip_chord = chord * 0.78
		thick = 0.21
	elif turboprop:
		tip_chord = chord * 0.64
		thick = 0.20
	elif regional:
		tip_chord = chord * 0.52
		thick = 0.13
	elif jet or business:
		tip_chord = chord * 0.48
		thick = 0.12
	_wing_pair(root, semi, chord, tip_chord, sweep, wing_y, thick, wing_mat, accent_mat, "MainWing", not glider)
	var tail_span := span * (0.43 if glider else (0.30 if regional else 0.34))
	var tail_chord := clampf(chord * 0.42, 0.42, 1.35)
	var tail_y := 0.96 if (business or glider) else (0.60 if regional else 0.38)
	_wing_pair(root, tail_span * 0.5, tail_chord, tail_chord * 0.72, 2.0, tail_y, 0.075, body_mat, accent_mat, "Tailplane", false, length * 0.36)
	_fin(root, length, tail_chord, tail_y, 1.55 * scale * (1.25 if regional else 1.0), accent_mat, body_mat, trim_mat)

	if trainer or bush:
		_prop(root, 0.0, 0.0, -length * 0.545, clampf(spec.propeller_diameter_m * 0.48, 0.72, 1.32), accent_mat, dark_mat, 3 if bush else 2)
	elif sport:
		_prop(root, 0.0, 0.0, -length * 0.545, clampf(spec.propeller_diameter_m * 0.49, 0.72, 1.25), accent_mat, dark_mat, 3)
	elif turboprop:
		for side in [-1.0, 1.0]:
			_engine(root, Vector3(side * span * 0.235, wing_y - 0.39, -0.16), 0.43, 1.42, true, accent_mat, metal_mat, dark_mat, 4)
	elif jet:
		_engine(root, Vector3(0.0, -0.10, length * 0.385), 0.40, 1.55, false, accent_mat, metal_mat, dark_mat, 0)
		_box(root, Vector3(0.16, 0.38, 0.46), Vector3(-width * 0.54, -0.04, length * 0.19), dark_mat, "LeftIntake")
		_box(root, Vector3(0.16, 0.38, 0.46), Vector3(width * 0.54, -0.04, length * 0.19), dark_mat, "RightIntake")
	elif business:
		for side in [-1.0, 1.0]:
			_engine(root, Vector3(side * width * 0.70, -0.13, length * 0.30), 0.40, 1.62, false, accent_mat, metal_mat, dark_mat, 0)
	elif regional:
		for side in [-1.0, 1.0]:
			_engine(root, Vector3(side * span * 0.265, wing_y - 0.42, -0.12), 0.62, 2.05, false, accent_mat, metal_mat, dark_mat, 0)
	if bush or trainer:
		_struts(root, semi, wing_y, span)
	if not glider:
		_windows(root, length, width, 8 if regional else (7 if turboprop else (6 if business else 0)), glass_mat, trim_mat)
	if gear_deployed:
		_gear(root, length, width, span, rubber_mat, metal_mat, hub_mat, bush, glider)
	_light(root, Vector3(-semi, wing_y, -0.20), Color(1.0, 0.06, 0.035))
	_light(root, Vector3(semi, wing_y, -0.20), Color(0.04, 1.0, 0.22))
	_light(root, Vector3(0.0, tail_y + 1.55 * scale, length * 0.43), Color(0.92, 0.96, 1.0))
	return root

static func _pattern(n: String) -> int:
	if n.contains("учеб"): return 0
	if n.contains("спортивный"): return 1
	if n.contains("реактивный") and not n.contains("бизнес"): return 2
	if n.contains("турбовинтовой"): return 3
	if n.contains("буш") or n.contains("stol"): return 4
	if n.contains("планёр"): return 5
	if n.contains("бизнес"): return 6
	if n.contains("региональный"): return 7
	return 0

static func _palette(p: int) -> Dictionary:
	match p:
		0: return {"base": Color(0.88,0.88,0.80), "accent": Color(0.92,0.28,0.07), "stripe": Color(0.05,0.13,0.24)}
		1: return {"base": Color(0.94,0.94,0.91), "accent": Color(0.82,0.05,0.08), "stripe": Color(0.04,0.10,0.25)}
		2: return {"base": Color(0.34,0.40,0.48), "accent": Color(0.98,0.42,0.12), "stripe": Color(0.05,0.76,0.88)}
		3: return {"base": Color(0.78,0.83,0.84), "accent": Color(0.95,0.66,0.12), "stripe": Color(0.10,0.22,0.38)}
		4: return {"base": Color(0.32,0.43,0.25), "accent": Color(0.94,0.78,0.18), "stripe": Color(0.09,0.16,0.10)}
		5: return {"base": Color(0.93,0.95,0.97), "accent": Color(0.10,0.34,0.78), "stripe": Color(0.10,0.72,0.88)}
		6: return {"base": Color(0.88,0.90,0.93), "accent": Color(0.04,0.13,0.28), "stripe": Color(0.76,0.56,0.18)}
		_: return {"base": Color(0.92,0.95,0.93), "accent": Color(0.02,0.43,0.43), "stripe": Color(0.06,0.14,0.23)}

static func _mat(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m

static func _livery(base: Color, accent: Color, stripe: Color, pattern: int, wing: bool) -> StandardMaterial3D:
	var size := Vector2i(128, 64)
	match pattern:
		0: size = Vector2i(128, 64) if not wing else Vector2i(128, 96)
		1: size = Vector2i(64, 128) if not wing else Vector2i(96, 128)
		2: size = Vector2i(160, 64) if not wing else Vector2i(160, 80)
		3: size = Vector2i(96, 96) if not wing else Vector2i(128, 80)
		4: size = Vector2i(64, 128) if not wing else Vector2i(96, 128)
		5: size = Vector2i(192, 48) if not wing else Vector2i(192, 64)
		6: size = Vector2i(128, 80) if not wing else Vector2i(160, 80)
		_: size = Vector2i(150, 60) if not wing else Vector2i(150, 90)
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var block := 4
	var columns := maxi(int(size.x / block), 1)
	var rows := maxi(int(size.y / block), 1)
	for y in range(size.y):
		for x in range(size.x):
			var px := int(x / block)
			var py := int(y / block)
			var u := float(px) / float(maxi(columns - 1, 1))
			var v := float(py) / float(maxi(rows - 1, 1))
			var color := base
			if pattern == 0:
				if absf(v - 0.27 - 0.03 * sin(u * TAU * 2.0)) < 0.07: color = accent
				elif absf(v - 0.74) < 0.04: color = stripe
			elif pattern == 1:
				if absf(u - (0.18 + 0.62 * v)) < 0.08: color = accent
				elif absf(u - (0.31 + 0.62 * v)) < 0.04: color = stripe
			elif pattern == 2:
				if fposmod(u * 1.25 + v * 2.0, 0.72) < 0.075: color = stripe
				elif py > rows - 5: color = accent
			elif pattern == 3:
				if u > 0.70 and v > 0.18 and v < 0.78: color = accent
				elif py < 4 or absf(u - 0.18) < 0.035: color = stripe
			elif pattern == 4:
				var camo := sin(float(px) * 0.48 + sin(float(py) * 0.62)) * sin(float(py) * 0.57 + float(px) * 0.27)
				if camo > 0.18: color = accent
				elif camo < -0.50: color = stripe
			elif pattern == 5:
				if absf(v - 0.49) < 0.12: color = accent
				elif absf(v - 0.66) < 0.035: color = stripe
			elif pattern == 6:
				if absf(v - 0.27) < 0.04: color = stripe
				elif absf(v - 0.40) < 0.025: color = accent
				elif v > 0.84: color = stripe
			else:
				if absf(v - (0.29 + 0.12 * sin(u * PI))) < 0.09: color = accent
				elif absf(v - (0.43 + 0.12 * sin(u * PI))) < 0.04 or px > columns - 10: color = stripe
			# Chunky pixels and a small tail insignia make the map read as pixel art.
			if wing and (py < 2 or py > rows - 3) and pattern in [0, 3, 7]: color = accent
			if px > columns - 9 and py > 3 and py < 11 and ((px + py) % 3 != 0): color = accent
			image.set_pixel(x, y, color)
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(image)
	m.albedo_color = Color.WHITE
	m.roughness = 0.72
	m.metallic = 0.07
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_uv(uc)
	st.add_vertex(c)

static func _fuselage(root: Node3D, length: float, width: float, height: float, material: Material) -> void:
	var rings: Array[Vector3] = [
		Vector3(-length*0.535,width*0.018,height*0.025), Vector3(-length*0.48,width*0.18,height*0.16),
		Vector3(-length*0.37,width*0.34,height*0.31), Vector3(-length*0.20,width*0.46,height*0.43),
		Vector3(0.0,width*0.50,height*0.48), Vector3(length*0.22,width*0.43,height*0.42),
		Vector3(length*0.40,width*0.29,height*0.29), Vector3(length*0.50,width*0.10,height*0.10),
		Vector3(length*0.525,width*0.018,height*0.02)
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := 16
	for ri in range(rings.size()-1):
		var a := rings[ri]
		var b := rings[ri+1]
		for j in range(segments):
			var t0 := TAU * float(j) / segments
			var t1 := TAU * float(j+1) / segments
			var p00 := Vector3(cos(t0)*a.y,sin(t0)*a.z,a.x)
			var p01 := Vector3(cos(t1)*a.y,sin(t1)*a.z,a.x)
			var p10 := Vector3(cos(t0)*b.y,sin(t0)*b.z,b.x)
			var p11 := Vector3(cos(t1)*b.y,sin(t1)*b.z,b.x)
			var u0 := float(j)/segments
			var u1 := float(j+1)/segments
			var v0 := float(ri)/float(rings.size()-1)
			var v1 := float(ri+1)/float(rings.size()-1)
			_tri(st,p00,p01,p11,Vector2(u0,v0),Vector2(u1,v0),Vector2(u1,v1))
			_tri(st,p00,p11,p10,Vector2(u0,v0),Vector2(u1,v1),Vector2(u0,v1))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "TaperedFuselage"
	mi.mesh = st.commit()
	mi.material_override = material
	root.add_child(mi)

static func _wing_pt(f: float, u: float, side: float, semi: float, root_chord: float, tip_chord: float, sweep: float, y: float, thick: float, upper: bool, zoff: float) -> Vector3:
	var ch := lerpf(root_chord, tip_chord, f)
	var z := zoff + sweep * f + ch * u
	var camber := sin(PI*u) * thick * (1.0 - 0.18*f)
	return Vector3(side*semi*f, y + 0.10*f + (camber if upper else -camber), z)

static func _wing_pair(root: Node3D, semi: float, root_chord: float, tip_chord: float, sweep_deg: float, y: float, thick: float, material: Material, accent: Material, label: String, controls: bool, zoff: float = -0.42) -> void:
	var sweep := tan(deg_to_rad(sweep_deg)) * semi
	for side in [-1.0, 1.0]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var span_steps := 6
		var chord_steps := 5
		for i in range(span_steps):
			for j in range(chord_steps):
				var f0 := float(i)/span_steps
				var f1 := float(i+1)/span_steps
				var u0 := float(j)/chord_steps
				var u1 := float(j+1)/chord_steps
				var p00 := _wing_pt(f0,u0,side,semi,root_chord,tip_chord,sweep,y,thick,true,zoff)
				var p01 := _wing_pt(f0,u1,side,semi,root_chord,tip_chord,sweep,y,thick,true,zoff)
				var p10 := _wing_pt(f1,u0,side,semi,root_chord,tip_chord,sweep,y,thick,true,zoff)
				var p11 := _wing_pt(f1,u1,side,semi,root_chord,tip_chord,sweep,y,thick,true,zoff)
				var uv00 := Vector2(u0,f0)
				var uv01 := Vector2(u1,f0)
				var uv10 := Vector2(u0,f1)
				var uv11 := Vector2(u1,f1)
				if side > 0.0:
					_tri(st,p00,p01,p11,uv00,uv01,uv11)
					_tri(st,p00,p11,p10,uv00,uv11,uv10)
				else:
					_tri(st,p00,p11,p01,uv00,uv11,uv01)
					_tri(st,p00,p10,p11,uv00,uv10,uv11)
				var q00 := _wing_pt(f0,u0,side,semi,root_chord,tip_chord,sweep,y,thick,false,zoff)
				var q01 := _wing_pt(f0,u1,side,semi,root_chord,tip_chord,sweep,y,thick,false,zoff)
				var q10 := _wing_pt(f1,u0,side,semi,root_chord,tip_chord,sweep,y,thick,false,zoff)
				var q11 := _wing_pt(f1,u1,side,semi,root_chord,tip_chord,sweep,y,thick,false,zoff)
				if side > 0.0:
					_tri(st,q00,q11,q01,uv00,uv11,uv01)
					_tri(st,q00,q10,q11,uv00,uv10,uv11)
				else:
					_tri(st,q00,q01,q11,uv00,uv01,uv11)
					_tri(st,q00,q11,q10,uv00,uv11,uv10)
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = label + ("Left" if side < 0.0 else "Right")
		mi.mesh = st.commit()
		mi.material_override = material
		root.add_child(mi)
		if controls:
			var fx: float = side * semi * 0.34
			var fz := zoff + sweep*0.34 + lerpf(root_chord,tip_chord,0.34)*0.88
			_box(root,Vector3(semi*0.30,0.055,maxf(root_chord*0.16,0.12)),Vector3(fx,y-0.035,fz),accent,label+"Flap")
			var ax: float = side * semi * 0.79
			var az := zoff + sweep*0.79 + lerpf(root_chord,tip_chord,0.79)*0.87
			_box(root,Vector3(semi*0.17,0.045,maxf(tip_chord*0.18,0.10)),Vector3(ax,y+0.025,az),accent,label+"Aileron")

static func _fin(root: Node3D, length: float, tail_chord: float, y: float, h: float, accent: Material, body: Material, trim: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.16,h,tail_chord*0.82)
	var fin := MeshInstance3D.new()
	fin.name = "VerticalFin"
	fin.mesh = mesh
	fin.position = Vector3(0.0,y+h*0.48,length*0.365)
	fin.material_override = accent
	root.add_child(fin)
	var rudder_mesh := BoxMesh.new()
	rudder_mesh.size = Vector3(0.055,h*0.62,tail_chord*0.20)
	var rudder := MeshInstance3D.new()
	rudder.name = "Rudder"
	rudder.mesh = rudder_mesh
	rudder.position = Vector3(0.0,y+h*0.62,length*0.365+tail_chord*0.28)
	rudder.material_override = trim
	root.add_child(rudder)
	_box(root,Vector3(0.18,0.09,tail_chord*0.75),Vector3(0.0,y+h*0.10,length*0.365),body,"TailRootFairing")

static func _cockpit(root: Node3D, length: float, width: float, glass: Material, frame: Material, inside: Material, seat: Material, dark: Material, pattern: int) -> void:
	var dome := SphereMesh.new()
	dome.radius = 1.0
	dome.height = 2.0
	dome.radial_segments = 16
	dome.rings = 8
	var canopy := MeshInstance3D.new()
	canopy.name = "TransparentCockpitCanopy"
	canopy.mesh = dome
	canopy.scale = Vector3(width*0.47,0.63,length*(0.205 if pattern == 5 else 0.19))
	canopy.position = Vector3(0.0,0.98,-length*0.17)
	canopy.material_override = glass
	root.add_child(canopy)
	_box(root,Vector3(width*0.72,0.10,length*0.19),Vector3(0.0,0.39,-length*0.13),inside,"CockpitFloor")
	_box(root,Vector3(width*0.84,0.22,0.15),Vector3(0.0,0.68,-length*0.335),inside,"InstrumentPanel")
	_box(root,Vector3(width*0.62,0.045,0.035),Vector3(0.0,0.80,-length*0.34),frame,"InstrumentPanelRim")
	for i in range(3):
		var sx := (float(i)-1.0)*width*0.20
		var sc := _mat(Color(0.025,0.20,0.23) if i != 1 else Color(0.08,0.16,0.22),0.30,0.10)
		_box(root,Vector3(width*0.13,0.09,0.018),Vector3(sx,0.72,-length*0.415),sc,"PixelFlightDisplay")
	for i in range(2):
		var sx := (float(i)-0.5)*width*0.34
		_box(root,Vector3(width*0.25,0.12,0.30),Vector3(sx,0.43,-length*0.075),seat,"PilotSeatCushion")
		_box(root,Vector3(width*0.25,0.43,0.105),Vector3(sx,0.67,-length*0.005),seat,"PilotSeatBack")
		_box(root,Vector3(0.035,0.28,0.035),Vector3(sx,0.76,-length*0.18),frame,"SeatSupport")
	_box(root,Vector3(0.045,0.30,0.045),Vector3(0.0,0.75,-length*0.22),frame,"ControlColumn")
	_box(root,Vector3(width*0.30,0.045,0.045),Vector3(0.0,0.90,-length*0.22),frame,"ControlYoke")
	_box(root,Vector3(width*0.48,0.055,0.045),Vector3(0.0,0.37,-length*0.29),dark,"PedalBar")
	for side in [-1.0,1.0]:
		_box(root,Vector3(0.035,0.07,length*0.32),Vector3(side*width*0.42,1.00,-length*0.17),frame,"CanopySideRail")
	_box(root,Vector3(width*0.78,0.045,0.05),Vector3(0.0,1.18,-length*0.365),frame,"WindshieldBow")
	_box(root,Vector3(width*0.78,0.04,0.05),Vector3(0.0,1.13,length*0.015),frame,"CanopyRearBow")

static func _windows(root: Node3D, length: float, width: float, count: int, glass: Material, trim: Material) -> void:
	if count <= 0: return
	for side in [-1.0,1.0]:
		for i in range(count):
			var z := lerpf(-length*0.06,length*0.25,float(i)/float(maxi(count-1,1)))
			_box(root,Vector3(0.035,0.15,0.23),Vector3(side*width*0.485,0.13,z),glass,"PassengerWindow")
			if i == 0 or i == count-1:
				_box(root,Vector3(0.045,0.19,0.035),Vector3(side*width*0.49,0.13,z-0.13),trim,"WindowFrame")

static func _engine(root: Node3D, pos: Vector3, radius: float, length: float, prop: bool, accent: Material, metal: Material, dark: Material, blades: int) -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius*0.87
	cyl.bottom_radius = radius
	cyl.height = length
	cyl.radial_segments = 14
	cyl.rings = 2
	var pod := MeshInstance3D.new()
	pod.name = "EngineNacelle"
	pod.mesh = cyl
	pod.position = pos
	pod.rotation.x = PI/2.0
	pod.material_override = metal
	root.add_child(pod)
	var intake_mesh := CylinderMesh.new()
	intake_mesh.top_radius = radius*0.90
	intake_mesh.bottom_radius = radius*0.90
	intake_mesh.height = 0.055
	intake_mesh.radial_segments = 14
	var intake := MeshInstance3D.new()
	intake.name = "EngineIntake"
	intake.mesh = intake_mesh
	intake.position = pos+Vector3(0.0,0.0,-length*0.51)
	intake.rotation.x = PI/2.0
	intake.material_override = dark
	root.add_child(intake)
	if prop:
		_prop(root,pos.x,pos.y,pos.z-length*0.56,radius*1.95,accent,dark,blades)
	else:
		var exhaust_mesh := CylinderMesh.new()
		exhaust_mesh.top_radius = radius*0.57
		exhaust_mesh.bottom_radius = radius*0.57
		exhaust_mesh.height = 0.07
		exhaust_mesh.radial_segments = 12
		var exhaust := MeshInstance3D.new()
		exhaust.mesh = exhaust_mesh
		exhaust.position = pos+Vector3(0.0,0.0,length*0.51)
		exhaust.rotation.x = PI/2.0
		exhaust.material_override = dark
		root.add_child(exhaust)
		for i in range(8):
			var fan := BoxMesh.new()
			fan.size = Vector3(0.035,radius*1.35,0.025)
			var blade := MeshInstance3D.new()
			blade.mesh = fan
			blade.position = pos+Vector3(0.0,0.0,-length*0.53)
			blade.rotation.z = TAU*float(i)/8.0
			blade.material_override = metal
			root.add_child(blade)

static func _prop(root: Node3D, x: float, y: float, z: float, radius: float, accent: Material, dark: Material, count: int) -> void:
	for i in range(count):
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.15,radius*1.78,0.10)
		var blade := MeshInstance3D.new()
		blade.name = "PropellerBlade"
		blade.mesh = mesh
		blade.position = Vector3(x,y,z)
		blade.rotation.z = TAU*float(i)/float(count)
		blade.material_override = accent
		root.add_child(blade)
	var hub_mesh := SphereMesh.new()
	hub_mesh.radius = 0.20
	hub_mesh.height = 0.34
	hub_mesh.radial_segments = 10
	hub_mesh.rings = 5
	var hub := MeshInstance3D.new()
	hub.mesh = hub_mesh
	hub.position = Vector3(x,y,z-0.07)
	hub.material_override = dark
	root.add_child(hub)

static func _struts(root: Node3D, semi: float, wing_y: float, span: float) -> void:
	var brace := _mat(Color(0.38,0.42,0.43),0.5,0.38)
	for side in [-1.0,1.0]:
		_box(root,Vector3(0.075,absf(wing_y)+0.10,0.075),Vector3(side*span*0.19,wing_y*0.5,-0.05),brace,"WingSupport")
		_box(root,Vector3(0.06,absf(wing_y)+0.12,0.06),Vector3(side*semi*0.45,wing_y*0.52,0.44),brace,"WingSupport")

static func _gear(root: Node3D, length: float, width: float, span: float, rubber: Material, metal: Material, hub: Material, bush: bool, glider: bool) -> void:
	var radius := 0.48 if bush else (0.20 if glider else 0.31)
	var gy := -width*0.82
	var gz := length*0.17
	if glider:
		_wheel(root,Vector3(0.0,gy,gz),radius,rubber,hub)
		_box(root,Vector3(0.08,absf(gy),0.08),Vector3(0.0,gy*0.50,gz),metal,"GliderGearLeg")
		return
	var track := minf(span*0.19,3.7)
	for side in [-1.0,1.0]:
		var wp := Vector3(side*track*0.5,gy,gz)
		_box(root,Vector3(0.11,absf(gy),0.12),Vector3(wp.x,gy*0.50,gz),metal,"MainGearStrut")
		_wheel(root,wp,radius,rubber,hub)
	var nose := Vector3(0.0,gy-0.02,-length*0.36)
	_box(root,Vector3(0.085,absf(gy),0.09),Vector3(0.0,gy*0.50,nose.z),metal,"NoseGearStrut")
	_wheel(root,nose,radius*0.78,rubber,hub)

static func _wheel(root: Node3D, pos: Vector3, radius: float, rubber: Material, hub_material: Material) -> void:
	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = radius
	tire_mesh.bottom_radius = radius
	tire_mesh.height = 0.18
	tire_mesh.radial_segments = 12
	var tire := MeshInstance3D.new()
	tire.name = "LandingWheel"
	tire.mesh = tire_mesh
	tire.position = pos
	tire.rotation.z = PI/2.0
	tire.material_override = rubber
	root.add_child(tire)
	var hm := CylinderMesh.new()
	hm.top_radius = radius*0.42
	hm.bottom_radius = radius*0.42
	hm.height = 0.19
	hm.radial_segments = 10
	var h := MeshInstance3D.new()
	h.mesh = hm
	h.position = pos
	h.rotation.z = PI/2.0
	h.material_override = hub_material
	root.add_child(h)

static func _box(root: Node3D, size: Vector3, pos: Vector3, material: Material, node_name: String) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
	root.add_child(instance)

static func _light(root: Node3D, pos: Vector3, color: Color) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.095
	mesh.height = 0.19
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color*2.0
	instance.material_override = mat
	root.add_child(instance)

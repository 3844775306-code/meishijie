extends SubViewportContainer
## 单杯独立空间。杯身、茶汤、浮冰和沉底配料共享相机，按订单状态重建。
var viewport := SubViewport.new()
var cup := Node3D.new()
var cache := {}
var signature := ""
var topping_count := 0
var ice_count := 0
var sealed := false
var active := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = false
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.handle_input_locally = false
	add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.85
	camera.position = Vector3(0,3.35,9)
	camera.look_at(Vector3(0,0.12,0))
	camera.current = true
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("ffeada")
	env.ambient_light_energy = 0.64
	camera.environment = env
	for lamp in [[Vector3(-4,6,5),1.12,Color("fff1e1")],[Vector3(3,4,-3),1.4,Color("fff6de")],[Vector3(4,1,4),0.38,Color("c6edff")]]:
		var light := DirectionalLight3D.new()
		viewport.add_child(light)
		light.light_color = lamp[2]
		light.light_energy = lamp[1]
		light.position = lamp[0]
		light.look_at(Vector3.ZERO)
	viewport.add_child(cup)
	resized.connect(_resize)
	_resize()


func _resize() -> void:
	var pixels := clampi(roundi(minf(size.x,size.y)),48,384)
	viewport.size = Vector2i(pixels,pixels)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _shape(mesh: PrimitiveMesh, point: Vector3, tint: String, gloss := 0.36) -> MeshInstance3D:
	var key := tint+str(gloss)
	if not cache.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(tint)
		mat.roughness = gloss
		if mat.albedo_color.a<1:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.render_priority = 2 if tint=="fff4da29" else 1
		cache[key] = mat
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = cache[key]
	part.position = point
	cup.add_child(part)
	return part


func _cone(bottom: float, top: float, y: float, h: float, tint: String) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 48
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = h
	return _shape(mesh, Vector3(0,y,0),tint,0.23)


func _bead(point: Vector3, r: float, tint: String) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = r
	sphere.height = 2*r
	sphere.radial_segments = 14
	sphere.rings = 7
	return _shape(sphere,point,tint,0.19)


func _cube(point: Vector3, r: float, tint: String, angle: float) -> void:
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE*r
	var block := _shape(cube,point,tint,0.15)
	block.rotation = Vector3(0.2,angle,-0.28)


func sync(order: Dictionary, step: int, shaking: bool, seconds: float) -> void:
	var sugar: String = order.get("糖度",["半糖"])[0] if step>=1 else "半糖"
	var ice: String = order.get("冰量",["去冰"])[0] if step>=2 else "去冰"
	var mix: String = order.get("加料",[""])[0] if step>=3 else ""
	var key := "%d/%s/%s/%s"%[step,sugar,ice,mix]
	var animate := shaking and not Settings.low_motion
	if key==signature and not animate and not active: return
	active = animate
	if signature!=key:
		signature = key
		_rebuild(step,sugar,ice,mix)
	cup.rotation = Vector3(0,0.1*sin(seconds*11),0.125*sin(seconds*21)) if animate else Vector3.ZERO
	cup.position.x = 0.095*sin(seconds*21) if animate else 0.0
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _rebuild(step: int, sugar: String, ice: String, mix: String) -> void:
	for part in cup.get_children():
		cup.remove_child(part)
		part.queue_free()
	sealed = step>=4
	_cone(0.71,0.98,0.0,2.48,"fff4da29")
	_cone(0.70,0.72,-1.24,0.085,"e9c197")
	_cone(1.005,1.005,1.24,0.065,"fff3de")
	var top := [-0.05,0.42,0.76,0.92,1.02][mini(4,step)] as float
	var radius := 0.67+(top+1.18)*0.104
	var color: String = {"无糖":"f5c98b","半糖":"d89454","全糖":"b86532"}[sugar]
	_cone(0.67,radius,(top-1.18)/2,top+1.18,color)
	_cone(radius,radius+0.008,top,0.085,"ffddac")
	for i in 11:
		var a := i*2.4
		_bead(Vector3(cos(a)*radius*0.82,top+0.035,sin(a)*radius*0.82),0.036+0.012*(i%3),"fff1cc")
	ice_count = 0 if ice=="去冰" else (2 if ice=="少冰" else 5)
	for i in ice_count:
		var a := i*2.4
		_cube(Vector3(cos(a)*0.52,top+0.11,sin(a)*0.52),0.32,"c7f6fff0",a)
	topping_count = 0
	if mix:
		for i in 17:
			var a := (float(i%9)-4.0)*0.34+0.12*(i/9)
			var pos := Vector3(sin(a),0,cos(a))*(0.65+0.025*(i/9))
			pos.y = -1.09+0.22*(i/9)+0.015*sin(i*7)
			if mix=="椰果":
				_cube(pos,0.164,"fff4c9",a)
			elif mix=="红豆":
				_bead(pos,0.092,"8e2c24").scale = Vector3(1.06,0.76,0.93)
			else:
				_bead(pos,0.118,"411c18")
			topping_count += 1
	# 杯套与压印。透明外壁只占一层，珍珠贴近前壁，避免被不透明茶汤遮住。
	_cone(0.795,0.837,-0.24,0.36,"b63520")
	_cone(0.795,0.80,-0.427,0.035,"ffc866")
	_cone(0.836,0.84,-0.05,0.035,"ffc866")
	_bead(Vector3(0,-0.23,0.833),0.24,"ffd17d").scale.z = 0.17
	_bead(Vector3(0,-0.23,0.872),0.163,"83231a").scale.z = 0.18
	for j in 3:
		_bead(Vector3((j-1)*0.076,-0.22+0.035*(j%2),0.906),0.045,"fff1c5")
	if sealed:
		_cone(1.018,0.98,1.3,0.08,"bb3926")
		_cone(0.927,0.925,1.351,0.028,"ffbd5b")
		var straw := _cone(0.065,0.065,1.50,0.80,"b33522")
		straw.position.x = 0.28
		straw.rotation.z = -0.32

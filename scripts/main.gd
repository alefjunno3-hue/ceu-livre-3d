extends Node3D
## Céu Livre 3D — jogo de avião de mundo aberto.
## O mundo inteiro é gerado por código (terreno, mar, cidade, aeroporto),
## o que mantém o repositório leve e facilita expandir o mapa depois.

const WORLD_SIZE := 25600.0
const TERRAIN_RES := 208
## Versão instalada. Para lançar uma atualização: aumente APP_VERSION,
## envie para o GitHub e o CI publica a Release com o APK novo.
## O app confere a última Release e bloqueia o jogo até o usuário atualizar.
const APP_VERSION := "0.30.0"
const GITHUB_REPO := "alefjunno3-hue/ceu-livre-3d"

var noise := FastNoiseLite.new()
var plane: Node3D
var propeller: Node3D
var camera: Camera3D
var speed := 42.0
var throttle := 0.55
var crashed := false
var camera_mode := 0 # 0 perseguição, 1 cabine, 2 cinematográfica
var elapsed := 0.0
var rings: Array = []
var ring_index := 0
var challenge_active := false
var score := 0
var clouds: Array = []
var boats: Array = []
var cars: Array = []
var people: Array = []
var road_cars: Array = []
var exploded := false
var shake := 0.0
var flash_light: OmniLight3D
var autopilot := false
var flap_on := false
var turbo_on := false
var brake_on := false
var autopilot_phase := 0
var on_ground := false
var prev_y := 0.0
var vertical_speed := 0.0
var land_button: Button
var joy_origin := Vector2.ZERO
var joy_active := false
var birds: Array = []
var prev_speed := 0.0
var stats := {"flight_seconds": 0.0, "flights": 0, "landings": 0, "crashes": 0,
	"max_altitude": 0.0, "max_speed": 0.0, "sound": true, "shadows": true}
var stats_save_timer := 0.0
var profile_panel: Panel
var world_env: Environment
var exhaust_smoke: GPUParticles3D
var force_check_feedback := false
var gps_index := -1
var building_grid := {}
var minimap_world: Control
var gps_panel: Panel
var heightmap_pe: Image
var autopilot_target := Vector3(-380, 8.6, 980)
const AIRPORTS := [[-380.0, 980.0, 8.6], [-6400.0, 400.0, 36.0], [-9200.0, 2600.0, 36.0],
	[-10600.0, -600.0, 36.0], [-11200.0, -6800.0, 36.0], [-4600.0, 6800.0, 36.0]]
var gps_total_game := 1.0
var gps_total_real_km := 0.0
const GPS_REAL_KM := {"Marco Zero": 12.0, "Boa Viagem": 8.0, "Aeroporto do Recife": 0.0,
	"Olinda": 15.0, "Caruaru": 130.0, "Garanhuns": 230.0, "Arcoverde": 256.0,
	"Serra Talhada": 415.0, "Petrolina": 712.0, "Jaboatão": 18.0, "Paulista": 22.0}
var gps_line: Line2D
var gps_beacon: MeshInstance3D
var gps_label: Label
const GPS_DESTINATIONS := [
	["Marco Zero", 903.0, -386.0], ["Boa Viagem", 920.0, 900.0],
	["Aeroporto do Recife", -380.0, 980.0], ["Olinda", 560.0, -1180.0],
	["Caruaru", -7000.0, 400.0], ["Garanhuns", -5200.0, 6800.0],
	["Arcoverde", -9800.0, 2600.0], ["Serra Talhada", -11200.0, -600.0],
	["Petrolina", -11800.0, -6800.0], ["Jaboatão", -250.0, 1650.0],
	["Paulista", 350.0, -1750.0],
]
var profile_label: Label
var accel_smooth := 0.0
var foam_rings: Array = []
var ai_planes: Array = []
var balloons: Array = []
var discovered := {}
var turbines: Array = []
var message_timer := 0.0

# Entrada (toque / teclado / controle)
var joy_value := Vector2.ZERO
var joy_touch_id := -1
var throttle_touch_id := -1

# HUD
var hud_speed: Label
var hud_alt: Label
var hud_heading: Label
var hud_score: Label
var hud_message: Label
var throttle_bar: ProgressBar
var joy_base: Panel
var joy_knob: Panel
var throttle_track: Panel
var minimap_marker: Label
var hud_place: Label
var throttle_knob: Panel

var screenshot_path := ""
var screenshot_shot := 1
var frame_count := 0

# Atualização obrigatória (GitHub Releases)
var update_required := false
var update_version := ""
var update_apk_url := ""
var update_notes := ""
var update_overlay: Control
var update_status: Label
var update_http: HTTPRequest
var download_http: HTTPRequest


func _ready() -> void:
	noise.seed = 20261230
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.00135
	noise.fractal_octaves = 5
	_parse_args()
	heightmap_pe = Image.new()
	heightmap_pe.load_png_from_buffer(Marshalls.base64_to_raw(
		FileAccess.get_file_as_string("res://assets/heightmap-pe.b64").strip_edges()))
	_load_stats()
	_build_environment()
	_build_terrain()
	_build_ocean()
	_build_vegetation()
	_build_city()
	_build_metro()
	_build_caruaru()
	_build_pernambuco()
	_build_interior_airports()
	_build_external_terrains()
	_build_parked_planes()
	_build_kenney_props()
	_build_real_roads()
	_build_street_buildings()
	_build_airport()
	_build_landmarks()
	_build_traffic()
	_build_people()
	_build_life()
	_build_clouds()
	_build_rings()
	_build_plane()
	_apply_streaming()
	_build_hud()
	_apply_settings()
	_reset_plane()
	if screenshot_path != "":
		_setup_screenshot_pose()
	else:
		_start_update_check()
		var timer := Timer.new()
		timer.wait_time = 600.0
		timer.autostart = true
		timer.timeout.connect(_start_update_check)
		add_child(timer)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			screenshot_path = arg.trim_prefix("--screenshot=")
		elif arg.begins_with("--shot="):
			screenshot_shot = int(arg.trim_prefix("--shot="))


# ---------------------------------------------------------------- terreno

func terrain_height(x: float, z: float) -> float:
	# Topografia melhorada inspirada em dados reais de Pernambuco (SRTM)
	# Costa baixa, Agreste/Sertão mais alto e com cristas, flattens preservados.
	var islands := [
		[0.0, 0.0, 1500.0, 160.0],
		[-1750.0, -1200.0, 850.0, 120.0],
		[1850.0, -1000.0, 950.0, 135.0],
		[-1500.0, 1350.0, 800.0, 90.0],
		[1750.0, 1500.0, 900.0, 105.0],
		[200.0, -2100.0, 750.0, 80.0],
	]
	var h := -18.0
	for isl in islands:
		var dx: float = x - isl[0]
		var dz: float = z - isl[1]
		var d2: float = (dx * dx + dz * dz) / (isl[2] * isl[2])
		h += isl[3] * exp(-d2 * 2.1)
	
	var mask: float = clamp((h + 15.0) / 65.0, 0.0, 1.0)
	
	# Ruído multi-escala + ridged (cristas de montanha)
	var n1 := noise.get_noise_2d(x * 0.9, z * 0.9)
	var n2 := noise.get_noise_2d(x * 2.3 + 400.0, z * 2.3)
	var n3 := noise.get_noise_2d(x * 5.2 + 900.0, z * 5.2)
	var ridged: float = 1.0 - absf(n1)
	h += n1 * 32.0 * mask
	h += n2 * 12.0 * mask
	h += n3 * 3.8 * mask
	h += ridged * ridged * 22.0 * mask
	
	# Blend com Recife realista
	var recife := _recife_height(x, z)
	var blend: float = clampf(1.0 - (Vector2(x, z - 120.0).length() - 2100.0) / 900.0, 0.0, 1.0)
	blend = blend * blend * (3.0 - 2.0 * blend)
	h = lerpf(h, recife, blend)
	
	# Aeroporto
	h = _flatten(h, x, z, -380.0, 980.0, 780.0, 6.0)
	
	# Relevo real de Pernambuco (heightmap enviado pelo Alef)
	if heightmap_pe and not heightmap_pe.is_empty():
		var u := clampf((x + 12800.0) / 25600.0, 0.0, 1.0)
		var v := clampf((z + 12800.0) / 25600.0, 0.0, 1.0)
		var px := int(u * float(heightmap_pe.get_width() - 1))
		var py := int(v * float(heightmap_pe.get_height() - 1))
		var h_real := heightmap_pe.get_pixel(px, py).r * 1144.0 * 0.055 - 4.0
		var interior := clampf((-x - 1400.0) / 2200.0, 0.0, 1.0)
		h = lerpf(h, maxf(h, h_real), interior * 0.85)
	# Agreste / Planalto da Borborema (elevações reais ~400-800 m, escaladas)
	var agreste: float = clampf((-x - 2200.0) / 2600.0, 0.0, 1.0)
	agreste = agreste * agreste * (3.0 - 2.0 * agreste)
	var plateau := 48.0 + noise.get_noise_2d(x * 0.75 + 250.0, z * 0.75) * 28.0
	plateau += (1.0 - abs(noise.get_noise_2d(x * 0.28, z * 0.28))) * 16.0
	h = lerpf(h, maxf(h, plateau), agreste)
	
	# Caruaru
	h = _flatten(h, x, z, -7000.0, 400.0, 900.0, 36.0)
	for ap in [[-6400.0, 400.0], [-9200.0, 2600.0], [-10600.0, -600.0],
			[-11200.0, -6800.0], [-4600.0, 6800.0]]:
		h = _flatten(h, x, z, ap[0], ap[1], 620.0, 36.0)
	return h


func _recife_height(x: float, z: float) -> float:
	var land_d := _coast_x(z) - x
	var t: float = clampf((land_d + 180.0) / 500.0, 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	var h := lerpf(-15.0, 8.0, t)
	
	# Morros a oeste (Dois Irmãos, etc.)
	var west: float = clampf((-x - 100.0) / 1450.0, 0.0, 1.0)
	var hill_noise := noise.get_noise_2d(x * 1.15, z * 1.15)
	h += west * west * (42.0 + hill_noise * 32.0 + (1.0 - abs(hill_noise)) * 14.0) * t
	
	# Olinda
	var olinda_d := Vector2(x - 480.0, z + 1180.0).length()
	h += 55.0 * exp(-olinda_d * olinda_d / (360.0 * 360.0)) * t
	
	h += noise.get_noise_2d(x * 2.6 + 700.0, z * 2.6) * 2.8 * t
	
	# Rios
	var rivers := [
		[[-1750.0, -480.0], [-950.0, -400.0], [-280.0, -310.0], [320.0, -335.0], [780.0, -385.0], [1180.0, -430.0]],
		[[-1250.0, -980.0], [-520.0, -820.0], [180.0, -660.0], [820.0, -540.0], [1120.0, -470.0]],
		[[320.0, -335.0], [420.0, 120.0], [560.0, 520.0], [760.0, 760.0]],
	]
	for river in rivers:
		for i in range(river.size() - 1):
			var d := _dist_to_segment(x, z, river[i][0], river[i][1], river[i + 1][0], river[i + 1][1])
			var rt: float = clampf((d - 42.0) / 75.0, 0.0, 1.0)
			rt = rt * rt * (3.0 - 2.0 * rt)
			h = lerpf(-5.0, h, rt)
	return h


func _coast_x(z: float) -> float:
	# Linha da costa do Recife de norte (Olinda) ao sul (Piedade)
	var pts := [[-2400.0, 350.0], [-1600.0, 620.0], [-950.0, 780.0], [-520.0, 1010.0],
		[-150.0, 905.0], [250.0, 935.0], [900.0, 965.0], [1550.0, 905.0], [2200.0, 480.0]]
	for i in range(pts.size() - 1):
		if z <= pts[i + 1][0]:
			var t: float = clampf((z - pts[i][0]) / (pts[i + 1][0] - pts[i][0]), 0.0, 1.0)
			return lerpf(pts[i][1], pts[i + 1][1], t * t * (3.0 - 2.0 * t))
	return 480.0


func _dist_to_segment(px: float, pz: float, ax: float, az: float, bx: float, bz: float) -> float:
	var abx := bx - ax
	var abz := bz - az
	var t: float = clampf(((px - ax) * abx + (pz - az) * abz) / maxf(abx * abx + abz * abz, 0.01), 0.0, 1.0)
	return Vector2(px - (ax + abx * t), pz - (az + abz * t)).length()


func _flatten(h: float, x: float, z: float, cx: float, cz: float, radius: float, target: float) -> float:
	var d := Vector2(x - cx, z - cz).length()
	var t: float = clamp(1.0 - (d - radius * 0.55) / (radius * 0.45), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	return lerpf(h, target, t)


func _terrain_color(h: float, slope: float, x: float, z: float) -> Color:
	var n := noise.get_noise_2d(x * 2.0 + 900.0, z * 2.0) * 0.06
	if h < 1.2:
		return Color(0.88, 0.73, 0.44).darkened(-n) # areia
	if h < 4.0:
		return Color(0.78, 0.66, 0.38).darkened(-n)
	if slope > 0.55 or h > 132.0:
		if h > 188.0:
			return Color(0.96, 0.97, 0.99) # neve
		return Color(0.45, 0.43, 0.42).darkened(-n) # rocha
	if h > 62.0:
		return Color(0.07, 0.33, 0.15).darkened(-n) # floresta densa
	return Color(0.19, 0.47, 0.22).darkened(-n) # grama


func _build_terrain() -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var half := WORLD_SIZE * 0.5
	var step := WORLD_SIZE / float(TERRAIN_RES)
	for iz in range(TERRAIN_RES + 1):
		for ix in range(TERRAIN_RES + 1):
			var x := -half + ix * step
			var z := -half + iz * step
			var h := terrain_height(x, z)
			var e := 6.0
			var hx := terrain_height(x + e, z) - terrain_height(x - e, z)
			var hz := terrain_height(x, z + e) - terrain_height(x, z - e)
			var normal := Vector3(-hx / (2.0 * e), 1.0, -hz / (2.0 * e)).normalized()
			verts.append(Vector3(x, h, z))
			normals.append(normal)
			colors.append(_terrain_color(h, 1.0 - normal.y, x, z))
	for iz in range(TERRAIN_RES):
		for ix in range(TERRAIN_RES):
			var a := iz * (TERRAIN_RES + 1) + ix
			var b := a + 1
			var c := a + TERRAIN_RES + 1
			var d := c + 1
			indices.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
varying vec3 world_pos;
varying vec3 normal_w;
varying vec4 vcolor;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x),
		mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	normal_w = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vcolor = COLOR;
}
void fragment() {
	float patch = vnoise(world_pos.xz * 0.012);
	float detail = vnoise(world_pos.xz * 0.55) * 0.6 + vnoise(world_pos.xz * 0.09) * 0.4;
	vec3 col = vcolor.rgb;
	float greenish = clamp(col.g - col.r, 0.0, 1.0) * 3.0;
	col = mix(col, vec3(0.30, 0.34, 0.10), smoothstep(0.55, 0.85, patch) * greenish * 0.55);
	col = mix(col, vec3(0.05, 0.20, 0.07), smoothstep(0.35, 0.05, patch) * greenish * 0.45);
	// Solo urbano da região metropolitana: concreto e malha de ruas
	vec4 urban[8] = vec4[8](
		vec4(150.0, 300.0, 900.0, 1250.0), vec4(-250.0, 1650.0, 750.0, 480.0),
		vec4(350.0, -1750.0, 600.0, 430.0), vec4(-1250.0, -150.0, 480.0, 580.0),
		vec4(-1650.0, -750.0, 430.0, 470.0), vec4(520.0, -1180.0, 330.0, 330.0),
		vec4(430.0, 1280.0, 420.0, 420.0), vec4(-1500.0, 900.0, 420.0, 420.0));
	float urban_mask = 0.0;
	for (int i = 0; i < 8; i++) {
		vec2 dd = abs(world_pos.xz - urban[i].xy) - urban[i].zw;
		urban_mask = max(urban_mask, 1.0 - smoothstep(-30.0, 60.0, max(dd.x, dd.y)));
	}
	urban_mask *= smoothstep(4.0, 8.0, world_pos.y) * (1.0 - smoothstep(55.0, 85.0, world_pos.y));
	vec2 grid = abs(fract(world_pos.xz / 34.0) - 0.5);
	float street = smoothstep(0.40, 0.485, max(grid.x, grid.y));
	vec3 urban_col = mix(vec3(0.50, 0.48, 0.45), vec3(0.34, 0.34, 0.35), street * 0.7);
	urban_col *= 0.82 + detail * 0.36;
	col = mix(col, urban_col, urban_mask * 0.92);
	float caatinga = smoothstep(-700.0, -2600.0, world_pos.x);
	col = mix(col, vec3(0.58, 0.47, 0.26) * (0.80 + detail * 0.40), caatinga * 0.92);
	float slope = 1.0 - normal_w.y;
	col = mix(col, vec3(0.32, 0.29, 0.27), smoothstep(0.28, 0.55, slope) * 0.8);
	col *= 0.80 + detail * 0.42;
	ALBEDO = col;
	ROUGHNESS = 0.96;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = "Terreno"
	add_child(mi)


func _build_ocean() -> void:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(7600, 15000)
	mesh.subdivide_width = 96
	mesh.subdivide_depth = 96
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode depth_draw_opaque, specular_schlick_ggx;
uniform vec4 deep : source_color = vec4(0.002, 0.045, 0.16, 1.0);
uniform vec4 shallow : source_color = vec4(0.01, 0.30, 0.42, 1.0);
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform vec4 sky_reflect : source_color = vec4(0.30, 0.45, 0.62, 1.0);
varying vec3 world_pos;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x),
		mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(world_pos.x * 0.045 + TIME * 1.4) * 0.35
		+ cos(world_pos.z * 0.038 + TIME * 1.1) * 0.35;
}
void fragment() {
	vec2 p1 = world_pos.xz * 0.045 + vec2(TIME * 0.55, TIME * 0.32);
	vec2 p2 = world_pos.xz * 0.11 - vec2(TIME * 0.42, TIME * 0.66);
	float e = 0.35;
	float h = vnoise(p1) + vnoise(p2) * 0.6;
	float hx = vnoise(p1 + vec2(e, 0.0)) + vnoise(p2 + vec2(e, 0.0)) * 0.6;
	float hz = vnoise(p1 + vec2(0.0, e)) + vnoise(p2 + vec2(0.0, e)) * 0.6;
	vec3 n = normalize(vec3((h - hx) * 0.38, 1.0, (h - hz) * 0.38));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.5);
	vec3 col = mix(deep.rgb, shallow.rgb, clamp(h * 0.45, 0.0, 1.0));
	col = mix(col, sky_reflect.rgb, clamp(fres * 0.85, 0.0, 1.0));
	// Espuma da arrebentação: faixas animadas nas águas rasas
	float foam_band = smoothstep(0.93, 0.995, sin(world_pos.x * 0.055 + world_pos.z * 0.04 - TIME * 1.35));
	float foam = foam_band * smoothstep(0.55, 0.85, h) * 0.16;
	col = mix(col, vec3(0.92, 0.96, 1.0), foam);
	ALBEDO = col;
	ROUGHNESS = 0.20;
	SPECULAR = 0.65;
	METALLIC = 0.05;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = Vector3(4600.0, 0.0, 0.0)
	mi.name = "Mar"
	add_child(mi)


func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.06, 0.30, 0.72).srgb_to_linear()
	sky_mat.sky_horizon_color = Color(0.78, 0.82, 0.90).srgb_to_linear()
	sky_mat.ground_bottom_color = Color(0.10, 0.30, 0.45).srgb_to_linear()
	sky_mat.ground_horizon_color = Color(0.70, 0.76, 0.86).srgb_to_linear()
	sky_mat.sun_angle_max = 24.0
	sky_mat.sun_curve = 0.06
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.58
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_enabled = true
	env.fog_light_color = Color(0.74, 0.80, 0.90).srgb_to_linear()
	env.fog_density = 0.00013
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.94
	env.adjustment_contrast = 1.13
	env.adjustment_saturation = 1.20
	var we := WorldEnvironment.new()
	we.environment = env
	world_env = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-36.0, -52.0, 0.0)
	sun.light_energy = 1.22
	sun.light_color = Color(1.0, 0.92, 0.80).srgb_to_linear()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 420.0
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 2.5
	add_child(sun)


# ---------------------------------------------------------------- helpers
func _mat(color: Color, roughness := 0.8, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color.srgb_to_linear()
	m.roughness = roughness
	m.metallic = metallic
	return m


func _emissive(color: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := _mat(color, 0.25)
	m.emission_enabled = true
	m.emission = emission.srgb_to_linear()
	m.emission_energy_multiplier = energy
	return m


func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	if size.y >= 12.0 and size.x >= 12.0 and size.z >= 12.0 and absf(pos.x) + absf(pos.z) > 60.0:
		_register_building(pos.x, pos.z, maxf(size.x, size.z) * 0.5, pos.y + size.y * 0.5)
	return mi


func _cylinder(parent: Node3D, pos: Vector3, r_top: float, r_bottom: float, height: float, mat: Material, rot := Vector3.ZERO, segments := 20) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = height
	mesh.radial_segments = segments
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _sphere(parent: Node3D, pos: Vector3, radius: float, mat: Material, scale := Vector3.ONE) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 10
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scale
	parent.add_child(mi)
	return mi


# ---------------------------------------------------------------- cenário
func _build_vegetation() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var spots: Array = []
	var tries := 0
	while spots.size() < 2400 and tries < 26000:
		tries += 1
		var x := rng.randf_range(-2950.0, 2950.0)
		var z := rng.randf_range(-2950.0, 2950.0)
		var h := terrain_height(x, z)
		if h < 6.0 or h > 88.0:
			continue
		if x > -650.0 and x < 1020.0 and z > -1600.0 and z < 1650.0:
			continue # cidade
		if Vector2(x + 380.0, z - 980.0).length() < 480.0:
			continue # aeroporto
		spots.append(Vector3(x, h, z))
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.35
	trunk_mesh.bottom_radius = 0.5
	trunk_mesh.height = 3.0
	trunk_mesh.radial_segments = 6
	trunk_mesh.material = _mat(Color(0.36, 0.24, 0.14))
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.1
	crown_mesh.bottom_radius = 2.6
	crown_mesh.height = 8.0
	crown_mesh.radial_segments = 8
	crown_mesh.material = _mat(Color(0.13, 0.45, 0.22))
	var trunks := MultiMesh.new()
	trunks.transform_format = MultiMesh.TRANSFORM_3D
	trunks.mesh = trunk_mesh
	trunks.instance_count = spots.size()
	var crowns := MultiMesh.new()
	crowns.transform_format = MultiMesh.TRANSFORM_3D
	crowns.mesh = crown_mesh
	crowns.instance_count = spots.size()
	for i in spots.size():
		var p: Vector3 = spots[i]
		var s := rng.randf_range(0.8, 1.7)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
		trunks.set_instance_transform(i, Transform3D(basis, p + Vector3(0, 1.5 * s, 0)))
		crowns.set_instance_transform(i, Transform3D(basis, p + Vector3(0, 6.2 * s, 0)))
	var t_node := MultiMeshInstance3D.new()
	t_node.multimesh = trunks
	add_child(t_node)
	var c_node := MultiMeshInstance3D.new()
	c_node.multimesh = crowns
	add_child(c_node)
	# Rochas costeiras
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 2.0
	rock_mesh.height = 4.0
	rock_mesh.radial_segments = 8
	rock_mesh.rings = 6
	rock_mesh.material = _mat(Color(0.48, 0.47, 0.46))
	var rocks := MultiMesh.new()
	rocks.transform_format = MultiMesh.TRANSFORM_3D
	rocks.mesh = rock_mesh
	rocks.instance_count = 260
	var placed := 0
	tries = 0
	while placed < 260 and tries < 6000:
		tries += 1
		var x := rng.randf_range(-2950.0, 2950.0)
		var z := rng.randf_range(-2950.0, 2950.0)
		var h := terrain_height(x, z)
		if h < -3.0 or h > 34.0:
			continue
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3(rng.randf_range(0.7, 2.4), rng.randf_range(0.4, 1.0), rng.randf_range(0.7, 2.4)))
		rocks.set_instance_transform(placed, Transform3D(basis, Vector3(x, h + 0.4, z)))
		placed += 1
	rocks.instance_count = placed
	var r_node := MultiMeshInstance3D.new()
	r_node.multimesh = rocks
	add_child(r_node)


func _facade_texture(base: Color, window: Color, seed_value: int) -> StandardMaterial3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := Image.create(128, 256, false, Image.FORMAT_RGB8)
	img.fill(base)
	for row in range(14):
		var y := 10 + row * 17
		img.fill_rect(Rect2i(0, y + 13, 128, 2), base.darkened(0.28))
		for col in range(7):
			var x := 7 + col * 17
			img.fill_rect(Rect2i(x - 1, y - 1, 13, 14), base.darkened(0.35))
			var r := rng.randf()
			var c := window
			if r < 0.22:
				c = Color(1.0, 0.82, 0.42)
			elif r < 0.45:
				c = window.lightened(0.45)
			elif r < 0.6:
				c = window.darkened(0.35)
			img.fill_rect(Rect2i(x, y, 11, 12), c)
			img.fill_rect(Rect2i(x, y, 11, 3), c.lightened(0.35))
	img.fill_rect(Rect2i(0, 238, 128, 18), base.darkened(0.45))
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.roughness = 0.42
	mat.metallic = 0.22
	return mat


func _road_ribbon(parent: Node3D, points: Array, width: float, mat: Material) -> void:
	for seg in range(points.size() - 1):
		var a: Vector3 = points[seg]
		var b: Vector3 = points[seg + 1]
		var steps := maxi(1, int(a.distance_to(b) / 42.0))
		for i in range(steps):
			var pos := a.lerp(b, (float(i) + 0.5) / float(steps))
			pos.y = maxf(terrain_height(pos.x, pos.z), 9.0) + 0.55
			var piece := _box(parent, pos, Vector3(width, 0.55, a.distance_to(b) / float(steps) + 3.0), mat)
			var target := a.lerp(b, float(i + 1) / float(steps))
			target.y = pos.y
			if pos.distance_to(target) > 0.1:
				piece.look_at_from_position(pos, target, Vector3.UP)


func _build_city() -> void:
	# Recife-PE em escala de jogo (~1:2,5): Boa Viagem, Marco Zero,
	# Centro, Casa Forte, Olinda e as avenidas reais ligando tudo.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var city := Node3D.new()
	city.name = "Recife"
	add_child(city)
	var palettes := [
		_facade_texture(Color(0.92, 0.90, 0.86), Color(0.16, 0.30, 0.45), 11),
		_facade_texture(Color(0.75, 0.80, 0.86), Color(0.10, 0.24, 0.40), 22),
		_facade_texture(Color(0.96, 0.82, 0.66), Color(0.20, 0.34, 0.48), 33),
		_facade_texture(Color(0.62, 0.72, 0.80), Color(0.08, 0.20, 0.36), 44),
	]
	var roof_mat := _mat(Color(0.25, 0.27, 0.30))
	var road_mat := _mat(Color(0.16, 0.16, 0.18), 0.95)
	# Avenidas reais (rotas)
	var routes := [
		[Vector3(938, 0, 1520), Vector3(948, 0, 900), Vector3(938, 0, 300), Vector3(885, 0, 40)], # Av. Boa Viagem
		[Vector3(770, 0, -190), Vector3(440, 0, 170), Vector3(70, 0, 550), Vector3(-210, 0, 890)], # Av. Agamenon Magalhães
		[Vector3(-210, 0, 890), Vector3(-320, 0, 1040)], # Av. Mascarenhas de Morais (aeroporto)
		[Vector3(70, 0, 550), Vector3(190, 0, 940), Vector3(340, 0, 1360)], # Av. Recife
		[Vector3(520, 0, -360), Vector3(575, 0, -810), Vector3(635, 0, -1260)], # Av. Norte / Olinda
		[Vector3(885, 0, 40), Vector3(770, 0, -190)], # Ponte do Pina
	]
	for route in routes:
		_road_ribbon(city, route, 17.0, road_mat)
	# Pontes sobre o Capibaribe
	for bridge in [[760.0, -385.0], [340.0, -335.0], [-260.0, -312.0]]:
		_box(city, Vector3(bridge[0], 13.5, bridge[1]), Vector3(20, 1.6, 150), _mat(Color(0.55, 0.57, 0.60), 0.7))
		for side in [-1.0, 1.0]:
			_box(city, Vector3(bridge[0] + side * 9.5, 15.2, bridge[1]), Vector3(1.0, 2.0, 150), _mat(Color(0.85, 0.85, 0.88), 0.6))
	# Boa Viagem e Pina: fileiras de torres de frente para o mar
	for row_x in [862.0, 782.0, 698.0]:
		var z := 300.0
		while z < 1500.0:
			z += rng.randf_range(52.0, 78.0)
			if rng.randf() < 0.14:
				continue
			var height := rng.randf_range(48.0, 96.0) if row_x > 800.0 else rng.randf_range(30.0, 68.0)
			var w := rng.randf_range(30.0, 42.0)
			_box(city, Vector3(row_x + rng.randf_range(-7, 7), 10.0 + height * 0.5, z),
				Vector3(w, height, w), palettes[rng.randi() % palettes.size()])
			_box(city, Vector3(row_x, 10.0 + height + 1.0, z), Vector3(w + 2.0, 2.0, w + 2.0), roof_mat)
	# Calçadão de Boa Viagem + coqueiros + guarda-sóis
	_box(city, Vector3(968, 10.4, 900), Vector3(15, 0.5, 1260), _mat(Color(0.82, 0.78, 0.72), 0.9))
	var trunk_mat := _mat(Color(0.45, 0.34, 0.20), 0.9)
	var frond_mat := _mat(Color(0.10, 0.45, 0.18), 0.85)
	for i in range(26):
		var pz := 300.0 + i * 48.0
		var palm := Node3D.new()
		palm.position = Vector3(962, 10.4, pz)
		_cylinder(palm, Vector3(0.8, 5.5, 0), 0.22, 0.34, 11.0, trunk_mat, Vector3(0, 0, deg_to_rad(-9)), 8)
		for f in range(7):
			var ang := f * TAU / 7.0
			_box(palm, Vector3(1.7 + cos(ang) * 2.6, 11.6, sin(ang) * 2.6), Vector3(5.6, 0.14, 1.0),
				frond_mat, Vector3(0, -ang, deg_to_rad(-24)))
		city.add_child(palm)
		if i % 2 == 0:
			var umb_colors := [Color(0.92, 0.30, 0.25), Color(0.15, 0.50, 0.90), Color(0.95, 0.75, 0.15), Color(0.20, 0.75, 0.45)]
			_cylinder(city, Vector3(1002 + (i % 3) * 16.0, 11.6, pz + 20.0), 0.1, 3.4, 1.6,
				_mat(umb_colors[i % 4], 0.7), Vector3.ZERO, 10)
	# Centro, Santo Antônio e São José
	for gx in range(8):
		for gz in range(9):
			if rng.randf() < 0.20:
				continue
			var x := 240.0 + gx * 66.0 + rng.randf_range(-7, 7)
			var z := -640.0 + gz * 72.0 + rng.randf_range(-7, 7)
			if absf(z + 340.0) < 62.0:
				continue # rio
			var height := rng.randf_range(16.0, 54.0)
			var w := rng.randf_range(26.0, 40.0)
			_box(city, Vector3(x, 10.0 + height * 0.5, z), Vector3(w, height, w),
				palettes[rng.randi() % palettes.size()])
			_box(city, Vector3(x, 10.0 + height + 1.0, z), Vector3(w + 2.0, 2.0, w + 2.0), roof_mat)
	# Casa Forte, Derby e Graças (mais baixos, a oeste do rio)
	for gx in range(7):
		for gz in range(8):
			if rng.randf() < 0.30:
				continue
			var x := -460.0 + gx * 92.0 + rng.randf_range(-10, 10)
			var z := -620.0 + gz * 96.0 + rng.randf_range(-10, 10)
			if absf(z + 330.0) < 66.0:
				continue
			var height := rng.randf_range(13.0, 38.0)
			var w := rng.randf_range(28.0, 44.0)
			_box(city, Vector3(x, 11.0 + height * 0.5, z), Vector3(w, height, w),
				palettes[rng.randi() % palettes.size()])
			_box(city, Vector3(x, 11.0 + height + 1.0, z), Vector3(w + 2.0, 2.0, w + 2.0), roof_mat)
	# Recife Antigo e Marco Zero
	var old_colors := [Color(0.95, 0.62, 0.30), Color(0.90, 0.40, 0.38), Color(0.96, 0.82, 0.45),
		Color(0.45, 0.70, 0.85), Color(0.92, 0.90, 0.84), Color(0.55, 0.80, 0.60)]
	for gx in range(3):
		for gz in range(7):
			var x := 845.0 + gx * 58.0
			var z := -560.0 + gz * 58.0
			if gz == 3 and gx == 1:
				continue # praça do Marco Zero
			var height := rng.randf_range(12.0, 21.0)
			_box(city, Vector3(x, 10.0 + height * 0.5, z), Vector3(44, height, 44),
				_mat(old_colors[rng.randi() % old_colors.size()], 0.75))
			_box(city, Vector3(x, 10.0 + height + 0.8, z), Vector3(46, 1.6, 46), _mat(Color(0.62, 0.32, 0.20), 0.85))
	# Praça do Marco Zero: rosa dos ventos + Torre de Cristal
	_cylinder(city, Vector3(903, 10.7, -386), 34.0, 34.0, 0.7, _mat(Color(0.88, 0.84, 0.76), 0.85), Vector3.ZERO, 36)
	_cylinder(city, Vector3(903, 11.15, -386), 20.0, 20.0, 0.35, _mat(Color(0.85, 0.30, 0.25), 0.8), Vector3.ZERO, 24)
	_cylinder(city, Vector3(903, 11.4, -386), 9.0, 9.0, 0.35, _mat(Color(0.15, 0.35, 0.65), 0.8), Vector3.ZERO, 18)
	_cylinder(city, Vector3(985, 42.0, -430), 2.2, 3.6, 64.0, _mat(Color(0.75, 0.85, 0.92), 0.18, 0.55), Vector3.ZERO, 14)
	_sphere(city, Vector3(985, 76.0, -430), 4.2, _emissive(Color(0.85, 0.92, 1.0), Color(0.7, 0.85, 1.0), 1.3))
	# Olinda: casinhas coloridas no morro + Sé
	for i in range(90):
		var x := rng.randf_range(330.0, 720.0)
		var z := rng.randf_range(-1480.0, -960.0)
		var gy := terrain_height(x, z)
		if gy < 14.0:
			continue
		var height := rng.randf_range(7.0, 13.0)
		_box(city, Vector3(x, gy + height * 0.5, z), Vector3(17, height, 17),
			_mat(old_colors[rng.randi() % old_colors.size()], 0.8))
		_box(city, Vector3(x, gy + height + 0.7, z), Vector3(19, 1.4, 19), _mat(Color(0.62, 0.32, 0.20), 0.85))
	var se_y := terrain_height(560.0, -1180.0)
	_box(city, Vector3(560, se_y + 11.0, -1180), Vector3(34, 22, 52), _mat(Color(0.96, 0.94, 0.90), 0.7))
	_box(city, Vector3(560, se_y + 30.0, -1202), Vector3(13, 38, 13), _mat(Color(0.96, 0.94, 0.90), 0.7))
	_cylinder(city, Vector3(560, se_y + 54.0, -1202), 0.4, 9.0, 12.0, _mat(Color(0.62, 0.32, 0.20), 0.8), Vector3.ZERO, 4)
	# Shopping Recife e Ilha do Retiro
	_box(city, Vector3(430, 22.0, 1280), Vector3(190, 24, 150), _mat(Color(0.88, 0.86, 0.82), 0.6))
	_box(city, Vector3(430, 35.5, 1280), Vector3(196, 3.0, 156), _mat(Color(0.25, 0.45, 0.70), 0.5))
	_box(city, Vector3(430, 10.6, 1435), Vector3(210, 0.5, 120), _mat(Color(0.30, 0.30, 0.33), 0.95))
	var stadium := TorusMesh.new()
	stadium.inner_radius = 46.0
	stadium.outer_radius = 74.0
	stadium.rings = 36
	stadium.ring_segments = 8
	stadium.material = _mat(Color(0.82, 0.30, 0.28), 0.7)
	var stadium_mi := MeshInstance3D.new()
	stadium_mi.mesh = stadium
	stadium_mi.position = Vector3(-170, 17.0, 260)
	stadium_mi.scale = Vector3(1, 0.42, 1.25)
	city.add_child(stadium_mi)
	_cylinder(city, Vector3(-170, 10.8, 260), 52.0, 52.0, 1.0, _mat(Color(0.16, 0.52, 0.20), 0.9), Vector3.ZERO, 28)
	# Barcos no porto e no rio
	for i in range(7):
		var boat := Node3D.new()
		boat.position = Vector3(1010.0 + (i % 3) * 42.0, 0.6, -700.0 + i * 85.0)
		boat.rotation.y = rng.randf_range(-0.4, 0.4)
		_box(boat, Vector3.ZERO, Vector3(7, 3.0, 20), _mat(Color(0.95, 0.95, 0.97), 0.4))
		_cylinder(boat, Vector3(0, 8, 0), 0.18, 0.18, 14.0, _mat(Color(0.4, 0.4, 0.42)))
		var sail := _box(boat, Vector3(0.1, 8.2, 2.2), Vector3(0.15, 11.0, 6.0),
			_mat(Color(1, 1, 1), 0.6), Vector3(0, 0, 0.12))
		sail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(boat)
		boats.append(boat)


func _build_airport() -> void:
	var ap := Node3D.new()
	ap.name = "Aeroporto"
	add_child(ap)
	var cx := -380.0
	var cz := 980.0
	var ground := 8.0
	# Pista (orientada norte-sul)
	_box(ap, Vector3(cx, ground + 0.3, cz), Vector3(48, 0.6, 730), _mat(Color(0.13, 0.13, 0.15), 0.95))
	for i in range(18):
		_box(ap, Vector3(cx, ground + 0.68, cz - 330.0 + i * 39.0), Vector3(1.6, 0.12, 18),
			_mat(Color(1, 1, 1), 0.7))
	for side in [-1.0, 1.0]:
		_box(ap, Vector3(cx + side * 20.0, ground + 0.68, cz), Vector3(1.4, 0.12, 710),
			_mat(Color(1, 1, 1), 0.7))
		for i in range(16):
			_sphere(ap, Vector3(cx + side * 26.0, ground + 1.6, cz - 350.0 + i * 47.0), 0.7,
				_emissive(Color(1.0, 0.85, 0.3), Color(1.0, 0.8, 0.25), 1.6))
	# Terminal e hangares
	_box(ap, Vector3(cx - 95.0, ground + 11.0, cz - 60.0), Vector3(70, 22, 120),
		_facade_texture(Color(0.88, 0.90, 0.92), Color(0.14, 0.34, 0.52), 55))
	_box(ap, Vector3(cx - 95.0, ground + 23.0, cz - 60.0), Vector3(76, 2.5, 126), _mat(Color(0.20, 0.45, 0.70), 0.5))
	for i in range(3):
		var hz := cz + 90.0 + i * 95.0
		_box(ap, Vector3(cx - 100.0, ground + 9.0, hz), Vector3(56, 18, 70), _mat(Color(0.72, 0.75, 0.78), 0.6, 0.3))
		var roof := CylinderMesh.new()
		roof.top_radius = 28.0
		roof.bottom_radius = 28.0
		roof.height = 70.0
		roof.radial_segments = 18
		roof.material = _mat(Color(0.85, 0.30, 0.28), 0.55)
		var roof_mi := MeshInstance3D.new()
		roof_mi.mesh = roof
		roof_mi.position = Vector3(cx - 100.0, ground + 18.0, hz)
		roof_mi.rotation_degrees = Vector3(90, 0, 0)
		roof_mi.scale = Vector3(1, 1, 0.42)
		ap.add_child(roof_mi)
	# Torre de controle
	_cylinder(ap, Vector3(cx + 85.0, ground + 22.0, cz - 130.0), 5.0, 7.0, 44.0, _mat(Color(0.92, 0.92, 0.94), 0.6))
	_cylinder(ap, Vector3(cx + 85.0, ground + 48.0, cz - 130.0), 11.0, 9.0, 9.0,
		_mat(Color(0.10, 0.28, 0.44), 0.15, 0.6))
	_cylinder(ap, Vector3(cx + 85.0, ground + 53.5, cz - 130.0), 12.5, 12.5, 2.0, _mat(Color(0.85, 0.30, 0.28), 0.5))
	# Biruta
	_cylinder(ap, Vector3(cx + 60.0, ground + 6.0, cz + 160.0), 0.25, 0.25, 12.0, _mat(Color(0.9, 0.9, 0.9)))
	_cylinder(ap, Vector3(cx + 64.5, ground + 11.5, cz + 160.0), 0.5, 1.6, 9.0,
		_mat(Color(1.0, 0.5, 0.1), 0.7), Vector3(0, 0, deg_to_rad(96.0)))


func _build_landmarks() -> void:
	# Farol na ilha noroeste
	var lh := Node3D.new()
	var lx := -1750.0
	var lz := -1200.0
	var ly := terrain_height(lx, lz)
	lh.position = Vector3(lx, ly, lz)
	add_child(lh)
	for i in range(5):
		var c := Color(0.92, 0.25, 0.22) if i % 2 == 0 else Color(0.97, 0.97, 0.97)
		_cylinder(lh, Vector3(0, 7.0 + i * 13.0, 0), 6.5 - i * 0.55, 7.2 - i * 0.55, 13.0, _mat(c, 0.6))
	_cylinder(lh, Vector3(0, 76.0, 0), 5.5, 5.5, 8.0, _mat(Color(0.15, 0.3, 0.45), 0.2, 0.4))
	_cylinder(lh, Vector3(0, 83.0, 0), 0.5, 7.0, 6.0, _mat(Color(0.2, 0.2, 0.24), 0.6))
	_sphere(lh, Vector3(0, 76.0, 0), 3.2, _emissive(Color(1.0, 0.9, 0.4), Color(1.0, 0.85, 0.3), 2.2))
	# Turbinas eólicas na ilha nordeste
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in range(6):
		var tx := 1850.0 + rng.randf_range(-340.0, 340.0)
		var tz := -1000.0 + rng.randf_range(-340.0, 340.0)
		var ty := terrain_height(tx, tz)
		if ty < 8.0:
			continue
		var turbine := Node3D.new()
		turbine.position = Vector3(tx, ty, tz)
		turbine.rotation.y = rng.randf() * TAU
		add_child(turbine)
		_cylinder(turbine, Vector3(0, 30, 0), 1.4, 2.4, 60.0, _mat(Color(0.95, 0.96, 0.97), 0.45))
		var hub := Node3D.new()
		hub.position = Vector3(0, 60, -2.5)
		turbine.add_child(hub)
		for b in range(3):
			var blade := _box(hub, Vector3(0, 13, 0), Vector3(1.7, 26, 0.35), _mat(Color(0.97, 0.97, 0.98), 0.4))
			var pivot := Node3D.new()
			pivot.rotation.z = b * TAU / 3.0
			hub.add_child(pivot)
			hub.remove_child(blade)
			pivot.add_child(blade)
		turbines.append(hub)
	# Ponte ligando a ilha principal à ilha das turbinas
	var bridge := Node3D.new()
	add_child(bridge)
	var a := Vector3(1080.0, 30.0, -580.0)
	var b := Vector3(1520.0, 30.0, -820.0)
	var mid := (a + b) * 0.5
	var length := a.distance_to(b)
	var deck := _box(bridge, mid, Vector3(16, 2.5, length), _mat(Color(0.35, 0.37, 0.40), 0.8))
	deck.look_at_from_position(mid, b, Vector3.UP)
	for t in [0.12, 0.38, 0.62, 0.88]:
		var p := a.lerp(b, t)
		_cylinder(bridge, Vector3(p.x, 8.0, p.z), 3.0, 3.6, 36.0, _mat(Color(0.62, 0.64, 0.66), 0.8))


func _build_clouds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var cloud_mat := StandardMaterial3D.new()
	cloud_mat.albedo_color = Color(1.0, 0.96, 0.92, 0.58).srgb_to_linear()
	cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cloud_mat.roughness = 1.0
	cloud_mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	for i in range(54):
		var cloud := Node3D.new()
		cloud.position = Vector3(rng.randf_range(-3100.0, 3100.0),
			rng.randf_range(280.0, 520.0), rng.randf_range(-3100.0, 3100.0))
		var puffs := rng.randi_range(3, 6)
		for j in range(puffs):
			var r := rng.randf_range(16.0, 38.0)
			var puff := _sphere(cloud, Vector3(j * r * 0.95 - puffs * r * 0.45,
				rng.randf_range(-4.0, 5.0), rng.randf_range(-12.0, 12.0)), r, cloud_mat,
				Vector3(1.35, 0.48, 1.0))
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cloud)
		clouds.append(cloud)


func _build_rings() -> void:
	var points := [
		Vector3(-380, 110, 480), Vector3(80, 170, 80), Vector3(580, 190, 420),
		Vector3(1020, 160, 40), Vector3(1420, 220, -560), Vector3(820, 270, -1020),
		Vector3(80, 250, -1180), Vector3(-840, 210, -940), Vector3(-1460, 260, -700),
		Vector3(-1020, 190, 160), Vector3(-560, 140, 700),
	]
	for i in points.size():
		var mesh := TorusMesh.new()
		mesh.inner_radius = 15.0
		mesh.outer_radius = 18.5
		mesh.rings = 40
		mesh.ring_segments = 12
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.78, 0.15).srgb_to_linear()
		mat.metallic = 0.65
		mat.roughness = 0.25
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.65, 0.1).srgb_to_linear()
		mat.emission_energy_multiplier = 0.7
		mesh.material = mat
		var ring := MeshInstance3D.new()
		ring.mesh = mesh
		ring.position = points[i]
		var next_p: Vector3 = points[(i + 1) % points.size()]
		var dir: Vector3 = next_p - points[i]
		dir.y = 0.0
		dir = dir.normalized()
		var side := Vector3.UP.cross(dir).normalized()
		ring.transform.basis = Basis(side, dir, -Vector3.UP)
		ring.visible = false
		add_child(ring)
		rings.append(ring)
	_update_ring_highlight()


func _update_ring_highlight() -> void:
	for i in rings.size():
		var ring: MeshInstance3D = rings[i]
		var mat: StandardMaterial3D = ring.mesh.material
		if i == ring_index:
			mat.albedo_color = Color(1.0, 0.82, 0.12).srgb_to_linear()
			mat.emission_energy_multiplier = 1.8
			ring.scale = Vector3.ONE
		elif i < ring_index:
			mat.albedo_color = Color(0.35, 0.9, 0.45).srgb_to_linear()
			mat.emission = Color(0.2, 0.8, 0.3).srgb_to_linear()
			mat.emission_energy_multiplier = 0.5
			ring.scale = Vector3.ONE * 0.92
		else:
			mat.albedo_color = Color(0.95, 0.75, 0.35, 0.75).srgb_to_linear()
			mat.emission_energy_multiplier = 0.25
			ring.scale = Vector3.ONE * 0.96


# ---------------------------------------------------------------- avião
func _build_plane() -> void:
	plane = Node3D.new()
	plane.name = "Aviao"
	plane.scale = Vector3.ONE * 0.85
	add_child(plane)
	var white := _mat(Color(0.97, 0.97, 0.98), 0.32, 0.08)
	var red := _mat(Color(0.88, 0.16, 0.20), 0.35, 0.08)
	var dark := _mat(Color(0.10, 0.12, 0.16), 0.45, 0.35)
	var glass := _mat(Color(0.08, 0.26, 0.46), 0.08, 0.75)
	# Fuselagem (frente = -Z)
	var fuselage := CapsuleMesh.new()
	fuselage.radius = 1.05
	fuselage.height = 8.6
	fuselage.radial_segments = 24
	fuselage.rings = 12
	fuselage.material = white
	var fus := MeshInstance3D.new()
	fus.mesh = fuselage
	fus.rotation_degrees = Vector3(90, 0, 0)
	fus.scale = Vector3(1, 1, 1)
	plane.add_child(fus)
	# Capô do motor e faixa vermelha
	_cylinder(plane, Vector3(0, 0, -3.55), 1.02, 0.82, 1.7, red, Vector3(deg_to_rad(90), 0, 0), 24)
	_cylinder(plane, Vector3(0, -0.18, 0.4), 1.07, 1.07, 5.6, red, Vector3(deg_to_rad(90), 0, 0), 24).scale = Vector3(1, 0.32, 1)
	# Cabine envidraçada
	_sphere(plane, Vector3(0, 0.72, -0.7), 0.92, glass, Vector3(0.92, 0.72, 1.75))
	_box(plane, Vector3(0, 0.98, 0.85), Vector3(1.25, 0.5, 1.7), white, Vector3(deg_to_rad(-9), 0, 0))
	# Asa principal (leve enflechamento) e pontas vermelhas
	for side in [-1.0, 1.0]:
		_box(plane, Vector3(side * 3.6, 0.28, -0.55), Vector3(7.2, 0.22, 1.9), white,
			Vector3(0, side * deg_to_rad(-5.0), side * deg_to_rad(3.5)))
		_box(plane, Vector3(side * 7.05, 0.55, -0.22), Vector3(0.35, 1.15, 1.55), red,
			Vector3(0, side * deg_to_rad(-5.0), side * deg_to_rad(-12.0)))
		_box(plane, Vector3(side * 5.6, 0.42, -0.38), Vector3(2.2, 0.26, 1.92), red,
			Vector3(0, side * deg_to_rad(-5.0), side * deg_to_rad(3.5)))
	# Cauda
	_box(plane, Vector3(0, 1.25, 3.85), Vector3(0.24, 2.5, 1.9), red, Vector3(deg_to_rad(-14), 0, 0))
	_box(plane, Vector3(0, 1.55, 4.15), Vector3(0.28, 1.1, 1.1), white, Vector3(deg_to_rad(-14), 0, 0))
	for side in [-1.0, 1.0]:
		_box(plane, Vector3(side * 1.85, 0.42, 3.95), Vector3(3.7, 0.18, 1.25), white,
			Vector3(0, side * deg_to_rad(6.0), side * deg_to_rad(2.0)))
	# Hélice
	propeller = Node3D.new()
	propeller.position = Vector3(0, 0, -4.55)
	plane.add_child(propeller)
	_cylinder(propeller, Vector3(0, 0, -0.25), 0.08, 0.42, 0.9, red, Vector3(deg_to_rad(-90), 0, 0), 16)
	for i in range(3):
		var pivot := Node3D.new()
		pivot.rotation.z = i * TAU / 3.0
		propeller.add_child(pivot)
		_box(pivot, Vector3(0, 1.55, 0), Vector3(0.34, 2.9, 0.10), dark, Vector3(0, deg_to_rad(18), 0))
		_box(pivot, Vector3(0, 2.88, 0), Vector3(0.36, 0.34, 0.11), _mat(Color(1.0, 0.82, 0.15), 0.4))
	# Disco translúcido da hélice girando + detalhes
	var prop_disk := CylinderMesh.new()
	prop_disk.top_radius = 3.05
	prop_disk.bottom_radius = 3.05
	prop_disk.height = 0.04
	prop_disk.radial_segments = 36
	var disk_mat := StandardMaterial3D.new()
	disk_mat.albedo_color = Color(0.08, 0.08, 0.10, 0.16).srgb_to_linear()
	disk_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disk_mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	prop_disk.material = disk_mat
	var disk_mi := MeshInstance3D.new()
	disk_mi.mesh = prop_disk
	disk_mi.rotation_degrees = Vector3(90, 0, 0)
	disk_mi.position = Vector3(0, 0, -4.62)
	disk_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plane.add_child(disk_mi)
	for side in [-1.0, 1.0]:
		for wi in range(3):
			_box(plane, Vector3(side * 1.02, 0.42, 0.7 + wi * 0.85), Vector3(0.06, 0.42, 0.55), glass)
		_cylinder(plane, Vector3(side * 0.75, -0.85, -3.1), 0.09, 0.09, 0.8, dark, Vector3(deg_to_rad(80), 0, 0), 10)
	_cylinder(plane, Vector3(0, 1.55, 1.2), 0.02, 0.05, 0.9, dark, Vector3(deg_to_rad(-18), 0, 0), 8)
	_sphere(plane, Vector3(0, 1.05, 2.6), 0.12, _emissive(Color(1, 0.2, 0.2), Color(1, 0.1, 0.1), 2.4))
	# Trem de pouso
	for side in [-1.0, 1.0]:
		_cylinder(plane, Vector3(side * 1.25, -1.25, -1.5), 0.09, 0.09, 1.5, dark, Vector3(0, 0, side * deg_to_rad(16)))
		_cylinder(plane, Vector3(side * 1.55, -1.95, -1.5), 0.52, 0.52, 0.34, dark, Vector3(0, 0, deg_to_rad(90)), 20)
		_cylinder(plane, Vector3(side * 1.55, -1.95, -1.5), 0.24, 0.24, 0.38, _mat(Color(0.8, 0.8, 0.82), 0.3, 0.6), Vector3(0, 0, deg_to_rad(90)), 16)
	_cylinder(plane, Vector3(0, -1.55, 3.6), 0.34, 0.34, 0.26, dark, Vector3(0, 0, deg_to_rad(90)), 16)
	# Luzes de navegação
	_sphere(plane, Vector3(-7.2, 0.5, -0.2), 0.18, _emissive(Color(1, 0.15, 0.15), Color(1, 0.1, 0.1), 2.0))
	_sphere(plane, Vector3(7.2, 0.5, -0.2), 0.18, _emissive(Color(0.15, 1, 0.35), Color(0.1, 1, 0.3), 2.0))
	# Fumaça do escapamento (código do Alef): intensidade com motor/velocidade
	exhaust_smoke = GPUParticles3D.new()
	exhaust_smoke.amount = 90
	exhaust_smoke.lifetime = 2.4
	exhaust_smoke.preprocess = 1.2
	exhaust_smoke.randomness = 0.45
	exhaust_smoke.visibility_aabb = AABB(Vector3(-14, -6, -4), Vector3(28, 16, 60))
	exhaust_smoke.position = Vector3(0, -0.55, -2.6)
	var smoke_mat := ParticleProcessMaterial.new()
	smoke_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	smoke_mat.emission_sphere_radius = 0.16
	smoke_mat.direction = Vector3(0, 0.12, 1)
	smoke_mat.spread = 15.0
	smoke_mat.initial_velocity_min = 2.0
	smoke_mat.initial_velocity_max = 4.5
	smoke_mat.gravity = Vector3(0, 0.55, 0)
	smoke_mat.scale_min = 0.35
	smoke_mat.scale_max = 1.05
	var smoke_curve := Curve.new()
	smoke_curve.add_point(Vector2(0.0, 0.35))
	smoke_curve.add_point(Vector2(0.35, 1.0))
	smoke_curve.add_point(Vector2(1.0, 2.3))
	var smoke_curve_tex := CurveTexture.new()
	smoke_curve_tex.curve = smoke_curve
	smoke_mat.scale_curve = smoke_curve_tex
	var smoke_grad := Gradient.new()
	smoke_grad.set_color(0, Color(0.86, 0.86, 0.89, 0.42))
	smoke_grad.add_point(0.4, Color(0.72, 0.72, 0.75, 0.26))
	smoke_grad.set_color(1, Color(0.62, 0.62, 0.66, 0.0))
	var smoke_grad_tex := GradientTexture1D.new()
	smoke_grad_tex.gradient = smoke_grad
	smoke_mat.color_ramp = smoke_grad_tex
	exhaust_smoke.process_material = smoke_mat
	var smoke_quad := QuadMesh.new()
	smoke_quad.size = Vector2(1.15, 1.15)
	var smoke_quad_mat := StandardMaterial3D.new()
	smoke_quad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_quad_mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	smoke_quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smoke_quad_mat.vertex_color_use_as_albedo = true
	smoke_quad.material = smoke_quad_mat
	exhaust_smoke.draw_pass_1 = smoke_quad
	plane.add_child(exhaust_smoke)
	# Câmera
	camera = Camera3D.new()
	camera.fov = 68.0
	camera.near = 1.0
	camera.far = 9000.0
	add_child(camera)
	# Som do motor gerado por código (altura varia com o acelerador)
	var player := AudioStreamPlayer.new()
	player.stream = _make_engine_sound()
	player.volume_db = -16.0
	player.name = "Motor"
	add_child(player)
	player.play()
	var wind := AudioStreamPlayer.new()
	wind.stream = _make_wind_sound()
	wind.volume_db = -34.0
	wind.name = "Vento"
	add_child(wind)
	wind.play()


func _reset_plane() -> void:
	stats["flights"] = int(stats["flights"]) + 1
	_save_stats()
	yaw_angle = 0.0
	pitch_angle = 0.0
	roll_angle = 0.0
	# Começa parado na cabeceira da pista do Aeroporto do Recife
	plane.global_transform = Transform3D(Basis.IDENTITY, Vector3(-380, 10.9, 1300))
	speed = 0.0
	throttle = 0.0
	crashed = false
	exploded = false
	autopilot = false
	on_ground = true
	plane.visible = true
	_show_message("🛫 Acelere o MOTOR para decolar!")
	_update_camera(1.0)


# ---------------------------------------------------------------- HUD
func _panel_style(color: Color, radius := 18) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.corner_radius_top_left = radius
	s.corner_radius_top_right = radius
	s.corner_radius_bottom_left = radius
	s.corner_radius_bottom_right = radius
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


func _hud_label(parent: Control, text: String, size: int, pos: Vector2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.position = pos
	label.horizontal_alignment = align
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUDLayer"
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	# Barra superior
	var top := Panel.new()
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.position = Vector2(-330, 14)
	top.size = Vector2(660, 64)
	top.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.12, 0.22, 0.62)))
	root.add_child(top)
	hud_speed = _hud_label(top, "0 km/h", 30, Vector2(22, 12))
	hud_alt = _hud_label(top, "0 m", 30, Vector2(225, 12))
	hud_heading = _hud_label(top, "N 0°", 30, Vector2(405, 12))
	hud_score = _hud_label(root, "★ 0   Exploração livre", 24, Vector2(24, 20))
	hud_message = _hud_label(root, "", 34, Vector2(0, 96), HORIZONTAL_ALIGNMENT_CENTER)
	hud_message.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hud_message.offset_left = 0
	hud_message.offset_right = 0
	hud_message.offset_top = 92
	hud_message.offset_bottom = 142
	# Mira central
	var cross := _hud_label(root, "+", 36, Vector2(-12, -26), HORIZONTAL_ALIGNMENT_CENTER)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.modulate = Color(1, 1, 1, 0.75)
	# Joystick (esquerda)
	joy_base = Panel.new()
	joy_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	joy_base.position = Vector2(46, -226)
	joy_base.size = Vector2(180, 180)
	joy_base.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.12, 0.22, 0.42), 90))
	root.add_child(joy_base)
	joy_knob = Panel.new()
	joy_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_knob.size = Vector2(76, 76)
	joy_knob.add_theme_stylebox_override("panel", _panel_style(Color(1, 1, 1, 0.78), 38))
	joy_base.add_child(joy_knob)
	joy_knob.position = Vector2(52, 52)
	_hud_label(joy_base, "VOO", 22, Vector2(64, -38))
	# Acelerador (direita)
	throttle_track = Panel.new()
	throttle_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	throttle_track.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	throttle_track.position = Vector2(-126, -292)
	throttle_track.size = Vector2(72, 262)
	throttle_track.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.12, 0.22, 0.42), 36))
	root.add_child(throttle_track)
	throttle_knob = Panel.new()
	throttle_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	throttle_knob.size = Vector2(72, 56)
	throttle_knob.add_theme_stylebox_override("panel", _panel_style(Color(0.90, 0.20, 0.22, 0.88), 28))
	throttle_track.add_child(throttle_knob)
	_hud_label(throttle_track, "MOTOR", 22, Vector2(-4, -38))
	throttle_bar = ProgressBar.new()
	throttle_bar.min_value = 0
	throttle_bar.max_value = 100
	throttle_bar.show_percentage = false
	throttle_bar.visible = false
	root.add_child(throttle_bar)
	_build_minimap(root)
	# Botões
	_make_button(root, "CÂMERA", Vector2(-250, 14), true, func() -> void:
		camera_mode = (camera_mode + 1) % 3
		_show_message(["Câmera de perseguição", "Câmera da cabine", "Câmera cinematográfica"][camera_mode]))
	_make_button(root, "REINICIAR", Vector2(-250, 70), true, func() -> void: _reset_plane())
	_make_button(root, "DESAFIO", Vector2(-250, 126), true, func() -> void: _toggle_challenge_panel(root))
	land_button = Button.new()
	land_button.text = "🛬 POUSAR AUTO"
	land_button.custom_minimum_size = Vector2(196, 50)
	land_button.add_theme_font_size_override("font_size", 22)
	land_button.add_theme_stylebox_override("normal", _panel_style(Color(0.10, 0.55, 0.28, 0.92), 16))
	land_button.add_theme_stylebox_override("pressed", _panel_style(Color(0.06, 0.38, 0.19, 0.95), 16))
	land_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	land_button.position = Vector2(-250, 182)
	land_button.visible = false
	land_button.pressed.connect(_toggle_autopilot)
	_make_button(root, "⚙ CONFIG", Vector2(-250, 232), true, func() -> void: _toggle_profile(root))
	_make_button(root, "🧭 GPS", Vector2(-250, 286), true, func() -> void: _toggle_gps_panel(root))
	_make_button(root, "✈ AVIÃO", Vector2(-250, 340), true, func() -> void: _toggle_hangar_panel(root))
	var ctrl_defs := [["🛑 FREIO", "brake"], ["🪂 FLAP", "flap"], ["🚀 TURBO", "turbo"]]
	for ci in range(3):
		var cb := Button.new()
		cb.text = str(ctrl_defs[ci][0])
		cb.custom_minimum_size = Vector2(150, 54)
		cb.size = Vector2(150, 54)
		cb.add_theme_font_size_override("font_size", 22)
		cb.add_theme_stylebox_override("normal", _panel_style(Color(0.04, 0.12, 0.22, 0.62), 16))
		cb.add_theme_stylebox_override("pressed", _panel_style(Color(0.88, 0.20, 0.22, 0.85), 16))
		cb.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		cb.position = Vector2(-660 + ci * 162, -74)
		var kind := str(ctrl_defs[ci][1])
		cb.pressed.connect(func() -> void:
			if kind == "brake":
				brake_on = not brake_on
				_show_message("🛑 Freio " + ("acionado" if brake_on else "solto"))
			elif kind == "flap":
				flap_on = not flap_on
				_show_message("🪂 Flap " + ("baixo — pouso lento" if flap_on else "recolhido"))
			else:
				turbo_on = not turbo_on
				_show_message("🚀 Turbo " + ("LIGADO!" if turbo_on else "desligado")))
		root.add_child(cb)
	_build_splash(root)
	root.add_child(land_button)


func _make_button(parent: Control, text: String, pos: Vector2, right: bool, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(196, 50)
	button.add_theme_font_size_override("font_size", 24)
	button.add_theme_stylebox_override("normal", _panel_style(Color(0.04, 0.12, 0.22, 0.62), 16))
	button.add_theme_stylebox_override("pressed", _panel_style(Color(0.88, 0.20, 0.22, 0.85), 16))
	if right:
		button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	button.position = pos
	button.pressed.connect(action)
	parent.add_child(button)


func _build_splash(root: Control) -> void:
	if screenshot_path != "":
		return
	var splash := Panel.new()
	splash.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.10, 0.22, 0.92)
	splash.add_theme_stylebox_override("panel", sb)
	root.add_child(splash)
	var art := TextureRect.new()
	var img := Image.new()
	img.load_jpg_from_buffer(Marshalls.base64_to_raw(FileAccess.get_file_as_string("res://assets/conceito-canva.b64").strip_edges()))
	art.texture = ImageTexture.create_from_image(img)
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.modulate = Color(1, 1, 1, 0.82)
	splash.add_child(art)
	var title := Label.new()
	title.text = "CÉU LIVRE 3D"
	title.add_theme_font_size_override("font_size", 74)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 3)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.position = Vector2(-330, 42)
	title.size = Vector2(660, 100)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	splash.add_child(title)
	var sub := Label.new()
	sub.text = "Recife e Região Metropolitana · v" + APP_VERSION
	sub.add_theme_font_size_override("font_size", 30)
	sub.add_theme_color_override("font_color", Color(1, 0.92, 0.75))
	sub.set_anchors_preset(Control.PRESET_CENTER_TOP)
	sub.position = Vector2(-330, 140)
	sub.size = Vector2(660, 48)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	splash.add_child(sub)
	var btn := Button.new()
	btn.text = "▶  TOCAR PARA VOAR"
	btn.add_theme_font_size_override("font_size", 38)
	btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	btn.position = Vector2(-240, -150)
	btn.size = Vector2(480, 84)
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.10, 0.62, 0.28, 0.95)
	bsb.corner_radius_top_left = 22
	bsb.corner_radius_top_right = 22
	bsb.corner_radius_bottom_left = 22
	bsb.corner_radius_bottom_right = 22
	btn.add_theme_stylebox_override("normal", bsb)
	btn.add_theme_stylebox_override("hover", bsb)
	btn.add_theme_stylebox_override("pressed", bsb)
	btn.pressed.connect(func() -> void: splash.queue_free())
	splash.add_child(btn)


func _show_message(text: String) -> void:
	if hud_message:
		hud_message.text = text
		hud_message.modulate = Color.WHITE
	message_timer = 3.2


# ---------------------------------------------------------------- voo
var yaw_angle := 0.0
var pitch_angle := 0.0
var roll_angle := 0.0
var crash_timer := 0.0
var key_c_was := false
var downloading_update := false


func _plane_basis() -> Basis:
	return Basis(Vector3.UP, yaw_angle) * Basis(Vector3.RIGHT, pitch_angle) * Basis(Vector3(0, 0, 1), -roll_angle)


func _input(event: InputEvent) -> void:
	if update_required:
		return
	var view := get_viewport().get_visible_rect().size
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		var joy_center := Vector2(136, view.y - 136)
		if touch.pressed:
			if touch.position.x < view.x * 0.45 and touch.position.y > view.y * 0.30 and joy_touch_id == -1:
				joy_touch_id = touch.index
				joy_origin = touch.position
				joy_active = true
				joy_base.position = joy_origin - Vector2(90, 90)
				joy_base.set_anchors_preset(Control.PRESET_TOP_LEFT)
				_update_joystick(touch.position, joy_origin)
				if autopilot:
					autopilot = false
					_show_message("Piloto automático desligado — você assumiu!")
			elif touch.position.x > view.x - 140.0 and touch.position.x < view.x - 36.0 and touch.position.y > view.y - 300.0 and touch.position.y < view.y - 16.0 and throttle_touch_id == -1:
				throttle_touch_id = touch.index
				_update_throttle_touch(touch.position, view)
		else:
			if touch.index == joy_touch_id:
				joy_touch_id = -1
				joy_active = false
				joy_value = Vector2.ZERO
				joy_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
				joy_base.position = Vector2(46, -226)
			if touch.index == throttle_touch_id:
				throttle_touch_id = -1
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == joy_touch_id:
			_update_joystick(drag.position, joy_origin)
		elif drag.index == throttle_touch_id:
			_update_throttle_touch(drag.position, view)


func _update_joystick(pos: Vector2, center: Vector2) -> void:
	var offset := (pos - center) / 78.0
	if offset.length() > 1.0:
		offset = offset.normalized()
	if offset.length() < 0.08:
		offset = Vector2.ZERO
	else:
		offset = offset.normalized() * pow(offset.length(), 1.35)
	joy_value = offset


func _update_throttle_touch(pos: Vector2, view: Vector2) -> void:
	throttle = clampf(1.0 - (pos.y - (view.y - 292.0)) / 262.0, 0.0, 1.0)


func _process(delta: float) -> void:
	elapsed += delta
	frame_count += 1
	_animate_ambient(delta)
	_update_traffic(delta)
	_update_passengers(delta)
	_update_engine_audio(delta)
	if world_env and plane:
		# Névoa atmosférica: aumenta e azula com a altitude (código do Alef, escala do jogo)
		var altitude := plane.global_position.y
		world_env.fog_density = clampf(0.00010 + altitude * 0.00000020, 0.00008, 0.00030)
		var height_factor := clampf(altitude / 650.0, 0.0, 1.0)
		world_env.fog_light_color = Color(0.74, 0.80, 0.90).srgb_to_linear().lerp(
			Color(0.55, 0.72, 0.95).srgb_to_linear(), height_factor * 0.55)
	if screenshot_path == "" and not crashed and not update_required:
		stats["flight_seconds"] = float(stats["flight_seconds"]) + delta
		stats["max_altitude"] = maxf(float(stats["max_altitude"]), plane.global_position.y)
		stats["max_speed"] = maxf(float(stats["max_speed"]), speed * 3.6)
		stats_save_timer += delta
		if stats_save_timer > 15.0:
			stats_save_timer = 0.0
			_save_stats()
	if screenshot_path != "":
		if screenshot_shot == 9 and frame_count == 26:
			_explode()
			camera.look_at(plane.global_position + Vector3(0, 5, 0), Vector3.UP)
		if frame_count == (36 if screenshot_shot == 9 else 30):
			_capture_screenshot()
		return
	if downloading_update and download_http:
		var total := download_http.get_body_size()
		var got := download_http.get_downloaded_bytes()
		if total > 0 and update_status:
			update_status.text = "Baixando atualização… %d%%" % int(got * 100.0 / total)
	if update_required:
		return
	if message_timer > 0.0:
		message_timer -= delta
		if hud_message and message_timer < 0.6:
			hud_message.modulate.a = maxf(message_timer / 0.6, 0.0)
	if crashed:
		crash_timer -= delta
		if crash_timer <= 0.0:
			_reset_plane()
		_update_camera(delta)
		_update_hud()
		return
	if autopilot:
		_autopilot_step(delta)
		propeller.rotation.z -= (10.0 + throttle * 65.0) * delta
		_update_camera(delta)
		_update_hud()
		return
	if on_ground:
		_ground_roll(delta)
		propeller.rotation.z -= (10.0 + throttle * 65.0) * delta
		_update_camera(delta)
		_update_hud()
		return
	# Entradas
	var pitch_input := -joy_value.y
	var roll_input := joy_value.x
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pitch_input += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		pitch_input -= 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		roll_input -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		roll_input += 1.0
	pitch_input = clampf(pitch_input + -Input.get_joy_axis(0, JOY_AXIS_LEFT_Y), -1.0, 1.0)
	roll_input = clampf(roll_input + Input.get_joy_axis(0, JOY_AXIS_LEFT_X), -1.0, 1.0)
	if Input.is_key_pressed(KEY_SHIFT):
		throttle = clampf(throttle + delta * 0.55, 0.0, 1.0)
	if Input.is_key_pressed(KEY_CTRL):
		throttle = clampf(throttle - delta * 0.55, 0.0, 1.0)
	if Input.is_key_pressed(KEY_SPACE):
		throttle = clampf(throttle - delta * 1.4, 0.0, 1.0)
	var key_c := Input.is_key_pressed(KEY_C)
	if key_c and not key_c_was:
		camera_mode = (camera_mode + 1) % 3
	key_c_was = key_c
	if Input.is_key_pressed(KEY_R):
		_reset_plane()
		return
	# Modelo de voo com sustentação, arrasto e efeito solo
	var authority := clampf(speed / 42.0, 0.45, 1.15) # comandos respondem mais com velocidade
	pitch_angle = clampf(pitch_angle + pitch_input * 1.05 * authority * delta, -1.05, 1.05)
	if absf(pitch_input) < 0.05:
		pitch_angle = lerpf(pitch_angle, 0.0, 1.0 - exp(-0.55 * delta))
	if absf(roll_input) > 0.05:
		roll_angle = clampf(roll_angle + roll_input * 1.9 * authority * delta, -1.25, 1.25)
	else:
		roll_angle = lerpf(roll_angle, 0.0, 1.0 - exp(-1.7 * delta))
	yaw_angle -= sin(roll_angle) * 0.85 * delta * clampf(46.0 / maxf(speed, 18.0), 0.55, 1.5)
	var target_speed := 16.0 + throttle * 76.0
	if turbo_on:
		target_speed *= 1.8
	if flap_on:
		target_speed *= 0.62
	if brake_on:
		target_speed = minf(target_speed, 14.0)
	var viagem := gps_index >= 0 and gps_total_real_km > 60.0 and plane.global_position.y > 110.0
	if viagem:
		target_speed *= 5.0 # cruzeiro de viagem longa (Recife-Caruaru = 130 km!)
	speed = lerpf(speed, target_speed, 1.0 - exp(-0.45 * delta))
	speed = clampf(speed - sin(pitch_angle) * 20.0 * delta, 11.0, 480.0 if viagem else (190.0 if turbo_on else 108.0))
	if speed < 24.0 and pitch_angle > 0.25:
		pitch_angle -= 0.8 * delta # estol: o nariz cai
	var basis := _plane_basis()
	plane.global_transform = Transform3D(basis, plane.global_position)
	var velocity := -basis.z * speed
	# Sustentação: depende da velocidade e do ângulo de ataque.
	# Devagar ou com nariz alto demais, o avião afunda (gravidade vence o lift).
	var lift_ratio := clampf(speed / (38.0 if flap_on else 52.0), 0.0, 1.18) * (1.0 - absf(pitch_angle) * 0.38)
	velocity.y += (lift_ratio - 1.0) * 10.0
	# Efeito solo: perto do chão, um colchão de ar amortece a descida (flare natural)
	var ground_below := maxf(terrain_height(plane.global_position.x, plane.global_position.z), 0.0)
	if _on_runway(plane.global_position):
		ground_below = maxf(ground_below, 8.6)
	var height_above := plane.global_position.y - ground_below
	if height_above < 20.0 and velocity.y < 0.0:
		velocity.y *= clampf(height_above / 20.0, 0.25, 1.0)
	plane.global_position += velocity * delta
	# Limites do mundo e teto
	var horizontal := Vector2(plane.global_position.x, plane.global_position.z)
	if absf(horizontal.x) > 12600.0 or absf(horizontal.y) > 12600.0:
		var desired := atan2(horizontal.x, horizontal.y)
		yaw_angle = lerp_angle(yaw_angle, desired, 1.0 - exp(-0.8 * delta))
		_show_message("Voltando para Pernambuco…")
	if plane.global_position.y > 3000.0:
		plane.global_position.y = 3000.0
		pitch_angle = minf(pitch_angle, 0.0)
	# Colisão com prédios: nada de atravessar!
	if _hits_building(plane.global_position):
		crashed = true
		crash_timer = 2.8
		_explode()
		_show_message("💥 Você bateu num prédio! Reiniciando o voo…")
		_update_camera(delta)
		_update_hud()
		return
	# Colisão com terreno/mar (pouso suave não explode!)
	vertical_speed = (plane.global_position.y - prev_y) / maxf(delta, 0.001)
	prev_y = plane.global_position.y
	var ground := maxf(terrain_height(plane.global_position.x, plane.global_position.z), 0.0)
	var surface := ground
	if _on_runway(plane.global_position):
		surface = maxf(surface, 8.6)
	var pp := plane.global_position
	if pp.x > -560.0 and pp.x < -160.0 and pp.z > 520.0 and pp.z < 1450.0:
		surface = maxf(surface, 8.6)
	if plane.global_position.y < surface + 2.3:
		var gentle := vertical_speed > -7.5 and absf(pitch_angle) < 0.38 and absf(roll_angle) < 0.5 and speed < 64.0 and ground > 0.5
		if gentle:
			on_ground = true
			plane.global_position.y = surface + 2.3
			pitch_angle = 0.0
			roll_angle = 0.0
			_show_message("🛬 Pouso suave! Acelere o MOTOR para decolar de novo.")
		else:
			crashed = true
			crash_timer = 2.8
			_explode()
			_show_message("💥 Você caiu! Reiniciando o voo…")
	propeller.rotation.z -= (10.0 + throttle * 65.0) * delta
	_check_ring()
	_update_camera(delta)
	_update_hud()


func _animate_ambient(delta: float) -> void:
	for cloud in clouds:
		cloud.position.x += delta * 3.2
		if cloud.position.x > 3300.0:
			cloud.position.x = -3300.0
	for i in boats.size():
		boats[i].position.y = 0.6 + sin(elapsed * 1.3 + i * 1.7) * 0.28
		boats[i].rotation.z = sin(elapsed * 0.9 + i) * 0.045
	for hub in turbines:
		hub.rotation.z += delta * 1.5
	for car in cars:
		var node: Node3D = car[0]
		if car[1] == 0:
			node.position.x += car[3] * delta
			if node.position.x > 780.0:
				node.position.x = 240.0
			if node.position.x < 240.0:
				node.position.x = 780.0
		else:
			node.position.z += car[3] * delta
			if node.position.z > 1500.0:
				node.position.z = 300.0
			if node.position.z < 300.0:
				node.position.z = 1500.0
	for ai in ai_planes:
		var node2: Node3D = ai[0]
		var angle: float = ai[4] + elapsed * ai[5]
		var center: Vector3 = ai[1]
		var radius: float = ai[2]
		node2.position = center + Vector3(cos(angle) * radius, sin(elapsed * 0.5 + ai[4]) * 6.0, sin(angle) * radius)
		var ahead := center + Vector3(cos(angle + 0.05 * signf(ai[5])) * radius, 0, sin(angle + 0.05 * signf(ai[5])) * radius)
		ahead.y = node2.position.y
		node2.look_at(ahead, Vector3.UP)
		node2.rotate_object_local(Vector3(0, 0, 1), -0.35 * signf(ai[5]))
	for i in balloons.size():
		var balloon: Node3D = balloons[i]
		balloon.position.y += sin(elapsed * 0.4 + i * 2.1) * delta * 2.2
		balloon.position.x += delta * 2.6
		if balloon.position.x > 3200.0:
			balloon.position.x = -3200.0
	for person in people:
		var pnode: Node3D = person[0]
		var pdir: float = person[2]
		if person[1] == 0:
			pnode.position.x += pdir * delta
			if pnode.position.x > 980.0:
				pnode.position.x = 825.0
			if pnode.position.x < 825.0:
				pnode.position.x = 980.0
		else:
			pnode.position.z += pdir * delta
			if pnode.position.z > 1500.0:
				pnode.position.z = 300.0
			if pnode.position.z < 300.0:
				pnode.position.z = 1500.0
		var swing := sin(elapsed * 7.0 + person[3]) * 0.55
		(person[4] as Node3D).rotation.x = swing
		(person[5] as Node3D).rotation.x = -swing
		(person[6] as Node3D).rotation.x = -swing * 0.8
		(person[7] as Node3D).rotation.x = swing * 0.8
		pnode.position.y = person[8] + absf(sin(elapsed * 7.0 + person[3])) * 0.09
	for rc in road_cars:
		rc[2] = fposmod(rc[2] + rc[3] * delta, 2.0)
		var t: float = rc[2] if rc[2] < 1.0 else 2.0 - rc[2]
		var pts: Array = rc[1]
		var total := 0.0
		for seg in range(pts.size() - 1):
			total += (pts[seg] as Vector3).distance_to(pts[seg + 1])
		var dist := t * total
		for seg in range(pts.size() - 1):
			var a: Vector3 = pts[seg]
			var b: Vector3 = pts[seg + 1]
			var seg_len := a.distance_to(b)
			if dist <= seg_len or seg == pts.size() - 2:
				var pos := a.lerp(b, clampf(dist / maxf(seg_len, 0.01), 0.0, 1.0))
				pos.y = maxf(terrain_height(pos.x, pos.z), 1.0) + 1.35
				var node3: Node3D = rc[0]
				var target := pos + (b - a).normalized() * (1.0 if rc[2] < 1.0 else -1.0)
				target.y = pos.y
				if pos.distance_to(target) > 0.1:
					node3.look_at_from_position(pos, target, Vector3.UP)
				break
			dist -= seg_len
	for bird in birds:
		var bnode: Node3D = bird[0]
		var bang: float = bird[3] + elapsed * bird[4]
		var bcenter: Vector3 = bird[1]
		bnode.position = bcenter + Vector3(cos(bang) * bird[2], sin(elapsed * 0.9 + bird[3] * 3.0) * 4.0, sin(bang) * bird[2])
		var bahead := bcenter + Vector3(cos(bang + 0.06 * signf(bird[4])) * bird[2], 0, sin(bang + 0.06 * signf(bird[4])) * bird[2])
		bahead.y = bnode.position.y
		bnode.look_at(bahead, Vector3.UP)
		var flap := sin(elapsed * 9.0 + bird[3] * 7.0) * 0.75
		(bird[5] as Node3D).rotation.z = flap
		(bird[6] as Node3D).rotation.z = -flap
	for fi in foam_rings.size():
		var ring2: MeshInstance3D = foam_rings[fi]
		var fpulse := 1.0 + sin(elapsed * 0.7 + fi * 1.3) * 0.012
		ring2.scale = Vector3(fpulse, 1.0, fpulse)
	if flash_light and flash_light.light_energy > 0.01:
		flash_light.light_energy = lerpf(flash_light.light_energy, 0.0, 1.0 - exp(-3.2 * delta))
	if ring_index < rings.size():
		var ring: MeshInstance3D = rings[ring_index]
		var pulse := 1.0 + sin(elapsed * 4.0) * 0.045
		ring.scale = Vector3.ONE * pulse


func _check_ring() -> void:
	if not challenge_active or ring_index >= rings.size():
		return
	var ring: MeshInstance3D = rings[ring_index]
	if plane.global_position.distance_to(ring.global_position) < 19.0:
		ring.visible = false
		ring_index += 1
		score += 100
		if ring_index >= rings.size():
			_show_message("Circuito completo! ★ %d — voo livre liberado" % score)
		else:
			_show_message("Anel %d de %d! ★ %d" % [ring_index, rings.size(), score])
		_update_ring_highlight()


func _update_camera(delta: float) -> void:
	plane.visible = not exploded
	var basis := _plane_basis()
	if camera_mode == 1:
		camera.global_position = plane.global_position + basis * Vector3(0, 2.1, -2.6)
		camera.look_at(camera.global_position - basis.z * 60.0 + Vector3(0, 1.0, 0), basis.y)
		camera.fov = 72.0
	elif camera_mode == 2:
		var angle := elapsed * 0.22
		var offset := Vector3(sin(angle) * 30.0, 9.0, cos(angle) * 30.0)
		camera.global_position = camera.global_position.lerp(
			plane.global_position + offset, 1.0 - exp(-3.0 * delta))
		camera.look_at(plane.global_position, Vector3.UP)
		camera.fov = 58.0
	else:
		var desired := plane.global_position + basis * Vector3(0, 4.4, 16.5)
		if delta >= 1.0:
			camera.global_position = desired
		else:
			camera.global_position = camera.global_position.lerp(desired, 1.0 - exp(-(4.5 + speed * 0.05) * delta))
		var look := plane.global_position + basis * Vector3(0, 1.4, -22.0)
		if camera.global_position.distance_to(look) > 0.5:
			camera.look_at(look, Vector3.UP)
		camera.fov = lerpf(camera.fov, 64.0 + minf(speed, 90.0) * 0.13, 1.0 - exp(-2.0 * delta))
	if shake > 0.01:
		camera.global_position += Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * shake
		shake = lerpf(shake, 0.0, 1.0 - exp(-2.6 * delta))
	# Vibração sutil da câmera com a velocidade e na corrida no solo (código do Alef)
	var vib := clampf(speed / 60.0, 0.0, 1.4) * 0.028
	if on_ground and speed > 10.0:
		vib += clampf(speed * 0.0022, 0.0, 0.11)
	if vib > 0.004 and camera_mode != 1:
		camera.global_position += Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * vib


func _update_hud() -> void:
	hud_speed.text = "%d km/h" % int(speed * 3.6)
	hud_alt.text = "%d m" % int(maxf(plane.global_position.y, 0.0))
	var heading := int(fposmod(rad_to_deg(-yaw_angle), 360.0))
	var points := ["N", "NE", "L", "SE", "S", "SO", "O", "NO"]
	hud_heading.text = "%s %d°" % [points[int(round(heading / 45.0)) % 8], heading]
	if challenge_active:
		hud_score.text = "★ %d   Anel %d/%d" % [score, mini(ring_index + 1, rings.size()), rings.size()]
	else:
		hud_score.text = "★ %d   Exploração livre" % score
	if minimap_marker:
		var mx := (plane.global_position.x + 12800.0) / 25600.0 * 756.0
		var my := (plane.global_position.z + 12800.0) / 25600.0 * 756.0
		if minimap_world:
			minimap_world.position = Vector2(126.0 - mx, 126.0 - my)
		minimap_marker.position = Vector2(126.0 - 9.0, 126.0 - 13.0)
		minimap_marker.rotation = -yaw_angle
		if gps_index >= 0 and gps_line and gps_line.visible:
			var dest: Array = GPS_DESTINATIONS[gps_index]
			var dx := (float(dest[1]) + 12800.0) / 25600.0 * 756.0
			var dy := (float(dest[2]) + 12800.0) / 25600.0 * 756.0
			# Rota em L estilo GTA: primeiro leste-oeste, depois norte-sul
			gps_line.points = PackedVector2Array([Vector2(mx, my), Vector2(dx, my), Vector2(dx, dy)])
			var dist_game := Vector2(plane.global_position.x - float(dest[1]),
				plane.global_position.z - float(dest[2])).length()
			var dist_km := gps_total_real_km * dist_game / gps_total_game
			if hud_place:
				hud_place.text = "🧭 %s · %.1f km" % [dest[0], dist_km]
			if dist_game < 180.0:
				_show_message("🧭 Você chegou: %s! ★" % dest[0])
				score += 50
				gps_index = -1
				gps_line.visible = false
				if gps_beacon:
					gps_beacon.visible = false
	_update_place()
	joy_knob.position = Vector2(52, 52) + joy_value * 52.0
	throttle_knob.position = Vector2(0, (1.0 - throttle) * 206.0)
	if land_button:
		var dist_airport := 1e9
		for ap in AIRPORTS:
			dist_airport = minf(dist_airport, Vector2(plane.global_position.x - ap[0],
				plane.global_position.z - ap[1]).length())
		land_button.visible = autopilot or (not on_ground and not crashed and dist_airport < 1600.0 and plane.global_position.y < 420.0)
		land_button.text = "✋ ASSUMIR" if autopilot else "🛬 POUSAR AUTO"


# ---------------------------------------------------------------- prints
func _setup_screenshot_pose() -> void:
	var poses := {
		1: [Vector3(-380, 92, 860), 0.0, 0.04, -0.14, Vector3(0, 5.5, 21), true],
		2: [Vector3(1420, 175, 980), 1.35, 0.0, 0.22, Vector3(6, 10, 44), false],
		3: [Vector3(-980, 280, -320), 0.69, 0.03, -0.26, Vector3(-9, 12, 46), false],
		4: [Vector3(1250, 240, -650), -1.04, 0.02, 0.25, Vector3(8, 10, 44), false],
		5: [Vector3(-1050, 150, 1050), 2.16, 0.02, -0.30, Vector3(-8, 9, 40), false],
		6: [Vector3(500, 780, 2350), 0.0, -0.12, 0.0, Vector3(0, 80, 210), true],
		7: [Vector3(1200, 150, -386), 1.57, 0.0, 0.0, Vector3(0, 1.7, -0.5), true],
		8: [Vector3(938, 34, 1280), 0.0, -0.06, 0.0, Vector3(6, 8, 40), true],
		9: [Vector3(-380, 40, 1150), 0.0, 0.0, 0.0, Vector3(0, 6, 30), true],
		10: [Vector3(-380, 70, 1500), 0.0, -0.05, 0.0, Vector3(0, 6, 26), true],
		11: [Vector3(-6450, 220, 400), 1.57, 0.0, 0.18, Vector3(6, 10, 46), false],
		12: [Vector3(-380, 110, 610), 0.0, 0.0, 0.0, Vector3(0, 5.5, 24), true],
		13: [Vector3(-380, 11, 1300), 0.0, 0.0, 0.0, Vector3(14, 6, 20), true],
		14: [Vector3(-380, 60, 1100), 0.0, 0.0, 0.0, Vector3(0, 7, 34), true],
	}
	var pose: Array = poses.get(screenshot_shot, poses[1])
	plane.global_position = pose[0]
	yaw_angle = pose[1]
	pitch_angle = pose[2]
	roll_angle = pose[3]
	plane.global_transform = Transform3D(_plane_basis(), plane.global_position)
	speed = 58.0
	throttle = 0.68
	propeller.rotation.z = 0.6
	var basis := _plane_basis()
	camera.global_position = plane.global_position + basis * (pose[4] as Vector3)
	camera.look_at(plane.global_position + basis * Vector3(0, 1.2, -26.0), Vector3.UP)
	camera.fov = 66.0
	_update_hud()
	if screenshot_shot == 14:
		_set_plane_model("res://assets/a320.b64")
	if screenshot_shot == 13:
		for i in range(6):
			_spawn_passenger(plane.global_position + Vector3(8.0, -2.2, -8.0 + i * 3.2), Color.from_hsv(i / 6.0, 0.8, 0.9))
	if screenshot_shot == 12:
		challenge_active = true
		for ring in rings:
			ring.visible = true
	if screenshot_shot == 9:
		plane.global_position.y = maxf(terrain_height(plane.global_position.x, plane.global_position.z), 0.0) + 3.0
	var hud := get_node_or_null("HUDLayer")
	if hud and not pose[5]:
		hud.visible = false


func _capture_screenshot() -> void:
	var image := get_viewport().get_texture().get_image()
	var err := image.save_png(screenshot_path)
	print("SCREENSHOT ", screenshot_path, " err=", err, " size=", image.get_size())
	get_tree().quit()


# ---------------------------------------------------------------- atualização obrigatória
func _version_newer(candidate: String, current: String) -> bool:
	var a := candidate.trim_prefix("v").split(".")
	var b := current.trim_prefix("v").split(".")
	for i in range(maxi(a.size(), b.size())):
		var av := int(a[i]) if i < a.size() else 0
		var bv := int(b[i]) if i < b.size() else 0
		if av != bv:
			return av > bv
	return false


func _start_update_check() -> void:
	if update_required:
		return
	# Se já sabemos de uma versão nova (mesmo offline), o bloqueio continua.
	var cfg := ConfigFile.new()
	if cfg.load("user://update.cfg") == OK:
		var cached := str(cfg.get_value("update", "version", ""))
		if cached != "" and _version_newer(cached, APP_VERSION):
			update_version = cached
			update_apk_url = str(cfg.get_value("update", "apk_url", ""))
			update_notes = str(cfg.get_value("update", "notes", ""))
			_show_update_overlay()
			return
	if update_http and update_http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	update_http = HTTPRequest.new()
	update_http.timeout = 12.0
	add_child(update_http)
	update_http.request_completed.connect(_on_update_check_completed)
	var url := "https://raw.githubusercontent.com/%s/main/version.txt" % GITHUB_REPO
	update_http.request(url, ["Accept: application/vnd.github+json", "User-Agent: CeuLivre3D-Android"])


func _on_update_check_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		if force_check_feedback:
			force_check_feedback = false
			_show_message("⚠️ Não consegui verificar agora. Confira a internet e tente de novo.")
		return # sem internet/sem release: joga normalmente, confere de novo depois
	var tag := body.get_string_from_utf8().strip_edges()
	if tag == "" or tag.length() > 20 or not _version_newer(tag, APP_VERSION):
		if force_check_feedback:
			force_check_feedback = false
			_show_message("✅ Você já está na versão mais recente (v%s)" % APP_VERSION)
		return
	force_check_feedback = false
	update_version = tag.trim_prefix("v")
	update_notes = "Nova versão do Céu Livre 3D disponível no GitHub."
	update_apk_url = "https://github.com/%s/releases/download/v%s/ceu-livre-3d-v%s.apk" % [GITHUB_REPO, update_version, update_version]
	var cfg := ConfigFile.new()
	cfg.set_value("update", "version", update_version)
	cfg.set_value("update", "apk_url", update_apk_url)
	cfg.set_value("update", "notes", update_notes)
	cfg.save("user://update.cfg")
	_show_update_overlay()


func _show_update_overlay() -> void:
	if update_required:
		return
	update_required = true
	joy_value = Vector2.ZERO
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	update_overlay = Panel.new()
	update_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	update_overlay.add_theme_stylebox_override("panel", _panel_style(Color(0.02, 0.07, 0.16, 0.94), 0))
	layer.add_child(update_overlay)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 90
	box.offset_right = -90
	box.offset_top = 24
	box.offset_bottom = -24
	box.add_theme_constant_override("separation", 16)
	update_overlay.add_child(box)
	var title := Label.new()
	title.text = "ATUALIZAÇÃO OBRIGATÓRIA"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.20))
	box.add_child(title)
	var info := Label.new()
	info.text = "Uma nova versão do Céu Livre 3D foi lançada no GitHub.\nVersão instalada: %s   →   Nova versão: %s\nPara continuar jogando, atualize agora." % [APP_VERSION, update_version]
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", 30)
	info.add_theme_color_override("font_color", Color.WHITE)
	box.add_child(info)
	if update_notes.strip_edges() != "":
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var notes := Label.new()
		notes.text = update_notes.left(900)
		notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		notes.add_theme_font_size_override("font_size", 24)
		notes.add_theme_color_override("font_color", Color(0.82, 0.90, 0.98))
		scroll.add_child(notes)
		box.add_child(scroll)
	update_status = Label.new()
	update_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	update_status.add_theme_font_size_override("font_size", 26)
	update_status.add_theme_color_override("font_color", Color(0.75, 0.88, 1.0))
	box.add_child(update_status)
	var update_button := Button.new()
	update_button.text = "⬇  ATUALIZAR AGORA"
	update_button.custom_minimum_size = Vector2(520, 92)
	update_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	update_button.add_theme_font_size_override("font_size", 38)
	update_button.add_theme_stylebox_override("normal", _panel_style(Color(0.88, 0.16, 0.20), 24))
	update_button.add_theme_stylebox_override("pressed", _panel_style(Color(0.65, 0.10, 0.14), 24))
	update_button.pressed.connect(_download_update)
	box.add_child(update_button)
	var browser_button := Button.new()
	browser_button.text = "Baixar pelo navegador"
	browser_button.custom_minimum_size = Vector2(420, 64)
	browser_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	browser_button.add_theme_font_size_override("font_size", 27)
	browser_button.add_theme_stylebox_override("normal", _panel_style(Color(0.10, 0.28, 0.48), 20))
	browser_button.pressed.connect(func() -> void:
		if update_apk_url != "":
			OS.shell_open(update_apk_url))
	box.add_child(browser_button)


func _download_update() -> void:
	if update_apk_url == "":
		OS.shell_open("https://github.com/%s/releases/latest" % GITHUB_REPO)
		return
	if OS.get_name() != "Android":
		OS.shell_open(update_apk_url)
		return
	if downloading_update:
		return
	downloading_update = true
	update_status.text = "Baixando atualização… 0%"
	download_http = HTTPRequest.new()
	download_http.download_file = "user://ceu-livre-3d-update.apk"
	download_http.use_threads = true
	add_child(download_http)
	download_http.request_completed.connect(_on_update_downloaded)
	if download_http.request(update_apk_url, ["User-Agent: CeuLivre3D-Android"]) != OK:
		downloading_update = false
		update_status.text = "Não consegui baixar pelo app. Use o botão do navegador."
		OS.shell_open(update_apk_url)


func _on_update_downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	downloading_update = false
	if result != HTTPRequest.RESULT_SUCCESS or (code != 200 and code != 0):
		update_status.text = "O download falhou. Tente de novo ou baixe pelo navegador."
		return
	update_status.text = "Download concluído! Abrindo o instalador do Android…\nSe o Android pedir, permita instalar apps desta fonte."
	var path := ProjectSettings.globalize_path("user://ceu-livre-3d-update.apk")
	if OS.shell_open(path) != OK:
		OS.shell_open(update_apk_url)


func _make_engine_sound() -> AudioStreamWAV:
	var mix_rate := 22050
	var frames := mix_rate * 2
	var data := PackedByteArray()
	data.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var noise_lp := 0.0
	for i in range(frames):
		var t := float(i) / mix_rate
		noise_lp = lerpf(noise_lp, rng.randf_range(-1.0, 1.0), 0.08)
		var v := 0.50 * sin(TAU * 55.0 * t) + 0.34 * sin(TAU * 110.0 * t) \
			+ 0.20 * sin(TAU * 165.0 * t) + 0.12 * sin(TAU * 220.0 * t) \
			+ 0.07 * sin(TAU * 330.0 * t) + 0.16 * noise_lp
		v *= 0.80 + 0.20 * sin(TAU * 27.5 * t)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 25000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = mix_rate
	stream.stereo = false
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = frames
	return stream


# ---------------------------------------------------------------- mundo vivo
const PLACES := [
	["Boa Viagem", 920.0, 900.0],
	["Marco Zero", 903.0, -386.0],
	["Olinda", 560.0, -1180.0],
	["Jaboatão dos Guararapes", -250.0, 1650.0],
	["Paulista", 350.0, -1750.0], ["Garanhuns", -5200.0, 6800.0],
	["Petrolina", -11800.0, -6800.0],
	["Camaragibe", -1250.0, -150.0],
	["São Lourenço da Mata", -1650.0, -750.0],
	["Caruaru", -7000.0, 400.0],
	["Garanhuns", -5200.0, 6800.0], ["Arcoverde", -9800.0, 2600.0],
	["Serra Talhada", -11200.0, -600.0], ["Petrolina", -11800.0, -6800.0],
	["Aeroporto do Recife", -380.0, 980.0],
	["Farol", -1750.0, -1200.0],
	["Turbinas Eólicas", 1850.0, -1000.0],
	["Ilha das Palmeiras", -1500.0, 1350.0],
	["Baía Azul", 1750.0, 1500.0],
	["Ponte do Arquipélago", 1300.0, -700.0],
]


func _update_place() -> void:
	if not hud_place or not plane or screenshot_path != "":
		if hud_place and plane:
			hud_place.text = "📍 Aeroporto · 0.3 km"
		return
		return
	var best_name := ""
	var best_dist := 1e9
	for place in PLACES:
		var d := Vector2(plane.global_position.x - place[1], plane.global_position.z - place[2]).length()
		if d < best_dist:
			best_dist = d
			best_name = place[0]
	hud_place.text = "📍 %s · %.1f km" % [best_name, best_dist / 1000.0]
	if best_dist < 380.0 and not discovered.has(best_name):
		discovered[best_name] = true
		score += 50
		_show_message("Você descobriu: %s! ★ %d" % [best_name, score])


func _build_minimap(root: Control) -> void:
	var panel := Panel.new()
	panel.position = Vector2(20, 64)
	panel.size = Vector2(252, 252)
	panel.clip_contents = true
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.16, 0.34, 0.72), 18))
	root.add_child(panel)
	minimap_world = Control.new()
	minimap_world.size = Vector2(756, 756)
	minimap_world.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(minimap_world)
	var map_img := Image.new()
	if map_img.load_jpg_from_buffer(Marshalls.base64_to_raw(
			FileAccess.get_file_as_string("res://assets/minimapa.b64").strip_edges())) == OK:
		var map_rect := TextureRect.new()
		map_rect.texture = ImageTexture.create_from_image(map_img)
		map_rect.size = Vector2(756, 756)
		map_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		map_rect.stretch_mode = TextureRect.STRETCH_SCALE
		minimap_world.add_child(map_rect)
	for place in PLACES:
		var marker := Panel.new()
		marker.position = Vector2((place[1] + 12800.0) / 25600.0 * 756.0 - 5.0,
			(place[2] + 12800.0) / 25600.0 * 756.0 - 5.0)
		marker.size = Vector2(11, 11)
		marker.add_theme_stylebox_override("panel", _panel_style(Color(1.0, 0.82, 0.15), 6))
		minimap_world.add_child(marker)
	minimap_marker = Label.new()
	minimap_marker.text = "▲"
	minimap_marker.add_theme_font_size_override("font_size", 20)
	minimap_marker.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
	minimap_marker.pivot_offset = Vector2(9, 13)
	panel.add_child(minimap_marker)
	gps_line = Line2D.new()
	gps_line.width = 5.0
	gps_line.default_color = Color(0.62, 0.25, 0.95, 0.95)
	gps_line.visible = false
	minimap_world.add_child(gps_line)
	hud_place = _hud_label(root, "", 24, Vector2(20, 324))


func _build_traffic() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	# Estrada ligando o aeroporto à cidade
	var road_points := [Vector3(770, 0, -190), Vector3(440, 0, 170), Vector3(70, 0, 550), Vector3(-210, 0, 890), Vector3(-320, 0, 1040)]
	var road_mat := _mat(Color(0.15, 0.15, 0.17), 0.95)
	for seg in range(road_points.size() - 1):
		var a: Vector3 = road_points[seg]
		var b: Vector3 = road_points[seg + 1]
		var steps := int(a.distance_to(b) / 55.0)
		for i in range(steps):
			var p := a.lerp(b, float(i) / maxf(steps, 1))
			p.y = maxf(terrain_height(p.x, p.z), 1.0) + 0.55
			var piece := _box(self, p, Vector3(13, 0.7, 58), road_mat)
			var target := a.lerp(b, float(i + 1) / maxf(steps, 1))
			target.y = p.y
			if p.distance_to(target) > 0.1:
				piece.look_at_from_position(p, target, Vector3.UP)
	# Carros nas ruas da cidade
	var car_colors := [Color(0.9, 0.25, 0.2), Color(0.15, 0.4, 0.9), Color(0.95, 0.8, 0.15),
		Color(0.92, 0.92, 0.94), Color(0.2, 0.75, 0.45), Color(0.95, 0.5, 0.1)]
	for i in range(42):
		var car := Node3D.new()
		var horizontal := i % 3 == 0
		var dir := 1.0 if rng.randf() < 0.5 else -1.0
		if horizontal:
			car.position = Vector3(rng.randf_range(260.0, 760.0), 11.2, -180.0 + float(rng.randi_range(0, 3)) * 74.0 + dir * 3.4)
			car.rotation.y = deg_to_rad(90.0) * dir
		else:
			car.position = Vector3(938.0 + dir * 4.2, 11.2, rng.randf_range(320.0, 1480.0))
			car.rotation.y = 0.0 if dir < 0.0 else deg_to_rad(180.0)
		_box(car, Vector3(0, 0.75, 0), Vector3(2.0, 0.85, 4.4), _mat(car_colors[i % car_colors.size()], 0.35, 0.3))
		_box(car, Vector3(0, 1.45, -0.2), Vector3(1.8, 0.7, 2.2), _mat(Color(0.10, 0.22, 0.38), 0.15, 0.5))
		for wx in [-0.95, 0.95]:
			for wz in [-1.45, 1.45]:
				_cylinder(car, Vector3(wx, 0.38, wz), 0.38, 0.38, 0.3, _mat(Color(0.05, 0.05, 0.06), 0.9), Vector3(0, 0, deg_to_rad(90)), 12)
		_box(car, Vector3(-0.62, 0.78, -2.22), Vector3(0.42, 0.3, 0.08), _emissive(Color(1, 0.95, 0.7), Color(1, 0.9, 0.55), 1.6))
		_box(car, Vector3(0.62, 0.78, -2.22), Vector3(0.42, 0.3, 0.08), _emissive(Color(1, 0.95, 0.7), Color(1, 0.9, 0.55), 1.6))
		_box(car, Vector3(-0.62, 0.78, 2.22), Vector3(0.42, 0.28, 0.08), _emissive(Color(0.9, 0.1, 0.1), Color(0.9, 0.08, 0.08), 1.4))
		_box(car, Vector3(0.62, 0.78, 2.22), Vector3(0.42, 0.28, 0.08), _emissive(Color(0.9, 0.1, 0.1), Color(0.9, 0.08, 0.08), 1.4))
		add_child(car)
		cars.append([car, 0 if horizontal else 1, 0.0, dir * rng.randf_range(11.0, 19.0)])
	# Outros aviões voando pelo arquipélago
	var routes := [
		[Vector3(700, 260, 600), 620.0, 0.055, Color(0.15, 0.45, 0.9)],
		[Vector3(-600, 330, -500), 900.0, -0.042, Color(0.95, 0.75, 0.12)],
		[Vector3(400, 420, -1100), 1100.0, 0.036, Color(0.9, 0.35, 0.55)],
	]
	for route in routes:
		var ai := Node3D.new()
		var body := CapsuleMesh.new()
		body.radius = 0.95
		body.height = 8.0
		body.material = _mat(Color(0.96, 0.96, 0.97), 0.35)
		var body_mi := MeshInstance3D.new()
		body_mi.mesh = body
		body_mi.rotation_degrees = Vector3(90, 0, 0)
		ai.add_child(body_mi)
		_box(ai, Vector3(0, 0.25, -0.4), Vector3(13.5, 0.2, 1.8), _mat(route[3], 0.4))
		_box(ai, Vector3(0, 1.15, 3.6), Vector3(0.22, 2.2, 1.6), _mat(route[3], 0.4))
		_box(ai, Vector3(0, 0.4, 3.7), Vector3(4.6, 0.16, 1.1), _mat(Color(0.96, 0.96, 0.97), 0.4))
		add_child(ai)
		ai_planes.append([ai, route[0], route[1], route[3], rng.randf() * TAU, route[2]])
	# Balões de ar quente
	var balloon_colors := [Color(0.9, 0.25, 0.3), Color(0.15, 0.55, 0.9), Color(0.95, 0.65, 0.1), Color(0.55, 0.3, 0.85)]
	for i in range(4):
		var balloon := Node3D.new()
		balloon.position = Vector3(rng.randf_range(-1800.0, 1800.0),
			rng.randf_range(210.0, 340.0), rng.randf_range(-1600.0, 1600.0))
		_sphere(balloon, Vector3.ZERO, 9.0, _mat(balloon_colors[i], 0.6), Vector3(1, 1.18, 1))
		_box(balloon, Vector3(0, -13.5, 0), Vector3(3.2, 2.6, 3.2), _mat(Color(0.45, 0.30, 0.16), 0.85))
		add_child(balloon)
		balloons.append(balloon)


# ---------------------------------------------------------------- pessoas e explosão
func _build_people() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var shirt_colors := [Color(0.9, 0.3, 0.25), Color(0.2, 0.45, 0.9), Color(0.95, 0.8, 0.2),
		Color(0.25, 0.75, 0.45), Color(0.9, 0.55, 0.85), Color(0.95, 0.95, 0.95), Color(0.95, 0.5, 0.12)]
	var skin_colors := [Color(0.98, 0.80, 0.62), Color(0.85, 0.62, 0.45), Color(0.62, 0.42, 0.30), Color(0.45, 0.30, 0.20)]
	for i in range(96):
		var person := Node3D.new()
		var horizontal := i % 4 == 0
		var dir := 1.0 if rng.randf() < 0.5 else -1.0
		var base_y := 10.55
		if horizontal:
			person.position = Vector3(rng.randf_range(830.0, 975.0), base_y, -386.0 + rng.randf_range(-26.0, 26.0))
			person.rotation.y = deg_to_rad(90.0) * dir
		else:
			person.position = Vector3(962.0 + rng.randf_range(-5.0, 5.0), base_y, rng.randf_range(320.0, 1480.0))
			person.rotation.y = deg_to_rad(180.0) if dir > 0.0 else 0.0
		var shirt := _mat(shirt_colors[i % shirt_colors.size()], 0.8)
		var pants := _mat(Color(0.16, 0.20, 0.38) if i % 3 else Color(0.25, 0.25, 0.28), 0.85)
		# Tronco e cabeça
		var torso := CapsuleMesh.new()
		torso.radius = 0.30
		torso.height = 1.05
		torso.material = shirt
		var torso_mi := MeshInstance3D.new()
		torso_mi.mesh = torso
		torso_mi.position = Vector3(0, 1.12, 0)
		person.add_child(torso_mi)
		_sphere(person, Vector3(0, 1.82, 0), 0.27, _mat(skin_colors[i % skin_colors.size()], 0.7))
		_sphere(person, Vector3(0, 1.95, 0.03), 0.28, _mat(Color(0.12, 0.09, 0.07), 0.9), Vector3(1, 0.72, 1))
		# Pernas e braços articulados (balançam ao andar)
		var limbs: Array = []
		for side in [-1.0, 1.0]:
			var leg := Node3D.new()
			leg.position = Vector3(side * 0.16, 0.82, 0)
			_box(leg, Vector3(0, -0.40, 0), Vector3(0.24, 0.82, 0.26), pants)
			person.add_child(leg)
			limbs.append(leg)
		for side in [-1.0, 1.0]:
			var arm := Node3D.new()
			arm.position = Vector3(side * 0.40, 1.48, 0)
			_box(arm, Vector3(0, -0.34, 0), Vector3(0.19, 0.72, 0.21), shirt)
			person.add_child(arm)
			limbs.append(arm)
		person.scale = Vector3.ONE * 1.3
		add_child(person)
		people.append([person, 0 if horizontal else 1, dir * rng.randf_range(2.2, 3.6),
			rng.randf() * TAU, limbs[0], limbs[1], limbs[2], limbs[3], base_y])
	# Carros na estrada aeroporto <-> cidade
	var road_points := [Vector3(770, 0, -190), Vector3(440, 0, 170), Vector3(70, 0, 550), Vector3(-210, 0, 890), Vector3(-320, 0, 1040)]
	var car_colors := [Color(0.9, 0.25, 0.2), Color(0.15, 0.4, 0.9), Color(0.95, 0.8, 0.15),
		Color(0.92, 0.92, 0.94), Color(0.2, 0.75, 0.45), Color(0.95, 0.5, 0.1)]
	for i in range(10):
		var car := Node3D.new()
		_box(car, Vector3(0, 0.75, 0), Vector3(2.0, 0.85, 4.4), _mat(car_colors[i % car_colors.size()], 0.35, 0.3))
		_box(car, Vector3(0, 1.45, -0.2), Vector3(1.8, 0.7, 2.2), _mat(Color(0.10, 0.22, 0.38), 0.15, 0.5))
		for wx in [-0.95, 0.95]:
			for wz in [-1.45, 1.45]:
				_cylinder(car, Vector3(wx, 0.38, wz), 0.38, 0.38, 0.3, _mat(Color(0.05, 0.05, 0.06), 0.9), Vector3(0, 0, deg_to_rad(90)), 12)
		_box(car, Vector3(-0.62, 0.78, -2.22), Vector3(0.42, 0.3, 0.08), _emissive(Color(1, 0.95, 0.7), Color(1, 0.9, 0.55), 1.6))
		_box(car, Vector3(0.62, 0.78, -2.22), Vector3(0.42, 0.3, 0.08), _emissive(Color(1, 0.95, 0.7), Color(1, 0.9, 0.55), 1.6))
		add_child(car)
		road_cars.append([car, road_points, rng.randf() * 2.0, rng.randf_range(0.016, 0.026)])


func _explode() -> void:
	stats["crashes"] = int(stats["crashes"]) + 1
	_save_stats()
	exploded = true
	plane.visible = false
	shake = 1.6
	var origin := plane.global_position + Vector3(0, 1.5, 0)
	# Bola de fogo
	var fire := GPUParticles3D.new()
	fire.amount = 140
	fire.lifetime = 1.1
	fire.one_shot = true
	fire.explosiveness = 0.92
	var fm := ParticleProcessMaterial.new()
	fm.direction = Vector3(0, 1, 0)
	fm.spread = 180.0
	fm.initial_velocity_min = 9.0
	fm.initial_velocity_max = 30.0
	fm.gravity = Vector3(0, 7.0, 0)
	fm.damping_min = 4.0
	fm.damping_max = 8.0
	fm.scale_min = 1.6
	fm.scale_max = 3.6
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.55, 1.0))
	grad.set_color(1, Color(0.95, 0.25, 0.05, 0.0))
	grad.add_point(0.45, Color(1.0, 0.55, 0.10, 0.95))
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	fm.color_ramp = ramp
	fire.process_material = fm
	var fire_mesh := SphereMesh.new()
	fire_mesh.radius = 1.0
	fire_mesh.height = 2.0
	fire_mesh.radial_segments = 10
	fire_mesh.rings = 6
	var fire_mat := StandardMaterial3D.new()
	fire_mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	fire_mat.vertex_color_use_as_albedo = true
	fire_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fire_mesh.material = fire_mat
	fire.draw_pass_1 = fire_mesh
	fire.global_position = origin
	add_child(fire)
	fire.emitting = true
	# Fumaça
	var smoke := GPUParticles3D.new()
	smoke.amount = 70
	smoke.lifetime = 2.6
	smoke.one_shot = true
	smoke.explosiveness = 0.75
	var sm := ParticleProcessMaterial.new()
	sm.direction = Vector3(0, 1, 0)
	sm.spread = 55.0
	sm.initial_velocity_min = 5.0
	sm.initial_velocity_max = 15.0
	sm.gravity = Vector3(0, 3.5, 0)
	sm.damping_min = 1.5
	sm.damping_max = 3.0
	sm.scale_min = 2.4
	sm.scale_max = 5.0
	var sgrad := Gradient.new()
	sgrad.set_color(0, Color(0.16, 0.16, 0.18, 0.85))
	sgrad.set_color(1, Color(0.35, 0.35, 0.38, 0.0))
	var sramp := GradientTexture1D.new()
	sramp.gradient = sgrad
	sm.color_ramp = sramp
	smoke.process_material = sm
	var smoke_mesh := SphereMesh.new()
	smoke_mesh.radius = 1.0
	smoke_mesh.height = 2.0
	smoke_mesh.radial_segments = 10
	smoke_mesh.rings = 6
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	smoke_mat.vertex_color_use_as_albedo = true
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mesh.material = smoke_mat
	smoke.draw_pass_1 = smoke_mesh
	smoke.global_position = origin
	add_child(smoke)
	smoke.emitting = true
	# Clarão
	if not flash_light:
		flash_light = OmniLight3D.new()
		flash_light.light_color = Color(1.0, 0.62, 0.25)
		flash_light.omni_range = 130.0
		add_child(flash_light)
	flash_light.global_position = origin + Vector3(0, 6, 0)
	flash_light.light_energy = 9.0
	# Som da explosão (gerado por código)
	var boom := AudioStreamPlayer.new()
	boom.stream = _make_boom_sound()
	boom.volume_db = -4.0
	add_child(boom)
	boom.play()
	var motor := get_node_or_null("Motor") as AudioStreamPlayer
	if motor:
		motor.stop()
		get_tree().create_timer(2.8).timeout.connect(func() -> void:
			if motor:
				motor.play())
	# Limpeza das partículas
	get_tree().create_timer(4.0).timeout.connect(func() -> void:
		if is_instance_valid(fire):
			fire.queue_free()
		if is_instance_valid(smoke):
			smoke.queue_free()
		if is_instance_valid(boom):
			boom.queue_free())


func _make_boom_sound() -> AudioStreamWAV:
	var rate := 22050
	var frames := int(rate * 1.6)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var low := 0.0
	for i in range(frames):
		var t := float(i) / rate
		var env := exp(-t * 3.4)
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.08)
		var sample := clampf((low * 2.4 + sin(t * TAU * 46.0) * 0.7 * exp(-t * 5.0)) * env, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 30000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream


# ---------------------------------------------------------------- pouso e piloto automático
func _on_runway(pos: Vector3) -> bool:
	return absf(pos.x + 380.0) < 30.0 and pos.z > 600.0 and pos.z < 1360.0


func _toggle_autopilot() -> void:
	if autopilot:
		autopilot = false
		_show_message("Piloto automático desligado — você assumiu!")
	elif not on_ground and not crashed:
		var best := 1e18
		for ap in AIRPORTS:
			var d := Vector2(plane.global_position.x - ap[0], plane.global_position.z - ap[1]).length()
			if d < best:
				best = d
				autopilot_target = Vector3(ap[0], ap[2], ap[1])
		autopilot = true
		autopilot_phase = 0
		_show_message("🛬 Piloto automático: alinhando com a pista…")


func _steer_towards(target: Vector3, target_speed: float, delta: float) -> void:
	var pos := plane.global_position
	var to := target - pos
	var desired_yaw := atan2(-to.x, -to.z)
	var yaw_diff := wrapf(desired_yaw - yaw_angle, -PI, PI)
	yaw_angle += clampf(yaw_diff, -0.36 * delta, 0.36 * delta)
	roll_angle = lerpf(roll_angle, clampf(-yaw_diff * 1.15, -0.45, 0.45), 1.0 - exp(-1.8 * delta))
	var desired_pitch := clampf(asin(clampf(to.y / maxf(to.length(), 1.0), -1.0, 1.0)), -0.32, 0.30)
	pitch_angle = lerpf(pitch_angle, desired_pitch, 1.0 - exp(-1.35 * delta))
	speed = lerpf(speed, target_speed, 1.0 - exp(-0.42 * delta))
	throttle = clampf((target_speed - 16.0) / 76.0, 0.0, 1.0)
	var basis := _plane_basis()
	plane.global_transform = Transform3D(basis, pos)
	plane.global_position += -basis.z * speed * delta
	prev_y = plane.global_position.y


func _autopilot_step(delta: float) -> void:
	var pos := plane.global_position
	if autopilot_phase == 0:
		# Ponto de aproximação ao sul da pista, alinhado para pousar rumo norte
		var approach := autopilot_target + Vector3(0, 96, 800)
		_steer_towards(approach, 44.0, delta)
		if pos.distance_to(approach) < 170.0:
			autopilot_phase = 1
			_show_message("🛬 Reta final — descendo para a pista…")
	else:
		# Reta final: desce mirando o toque em z=1220
		var glide_y := autopilot_target.y + 2.3 + maxf(0.0, pos.z - (autopilot_target.z + 240.0)) * 0.052
		var target := Vector3(autopilot_target.x, glide_y, autopilot_target.z + 170.0)
		_steer_towards(target, 27.0, delta)
		pos = plane.global_position
		if pos.y <= autopilot_target.y + 2.6 or pos.z < autopilot_target.z + 180.0:
			plane.global_position.y = autopilot_target.y + 2.3
			pitch_angle = 0.0
			roll_angle = 0.0
			autopilot = false
			on_ground = true
			throttle = 0.0
			stats["landings"] = int(stats["landings"]) + 1
			_save_stats()
			_show_message("🛬 Pouso automático concluído! Acelere o MOTOR para decolar.")


func _ground_roll(delta: float) -> void:
	# Rolagem no solo: acelera com o MOTOR, freia sozinho, decola com velocidade
	var pitch_input := -joy_value.y
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pitch_input += 1.0
	if Input.is_key_pressed(KEY_SHIFT):
		throttle = clampf(throttle + delta * 0.55, 0.0, 1.0)
	if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_SPACE):
		throttle = clampf(throttle - delta * 0.9, 0.0, 1.0)
	speed = clampf(speed + (throttle * 26.0 - 4.5 - speed * 0.10) * delta, 0.0, 95.0)
	yaw_angle -= joy_value.x * 0.55 * delta * clampf(speed / 22.0, 0.0, 1.0)
	pitch_angle = lerpf(pitch_angle, clampf((speed - 30.0) * 0.012, 0.0, 0.17) if throttle > 0.6 else 0.0, 1.0 - exp(-1.6 * delta))
	roll_angle = lerpf(roll_angle, 0.0, 1.0 - exp(-2.5 * delta))
	var basis := _plane_basis()
	plane.global_transform = Transform3D(basis, plane.global_position)
	plane.global_position += -basis.z * speed * delta
	var ground := maxf(terrain_height(plane.global_position.x, plane.global_position.z), 0.0)
	var surface := ground
	if _on_runway(plane.global_position):
		surface = maxf(surface, 8.6)
	var pp := plane.global_position
	if pp.x > -560.0 and pp.x < -160.0 and pp.z > 520.0 and pp.z < 1450.0:
		surface = maxf(surface, 8.6)
	plane.global_position.y = surface + 2.3
	prev_y = plane.global_position.y
	if speed > 38.0 and (pitch_input > 0.25 or throttle > 0.92):
		on_ground = false
		_show_message("🛫 Decolando suavemente…")


# ---------------------------------------------------------------- vida: pássaros e espuma do mar
func _build_life() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2027
	# Bandos de pássaros circulando as ilhas
	var flocks := [
		[Vector3(920, 150, 900), 420.0], [Vector3(-380, 130, 980), 380.0],
		[Vector3(-1750, 170, -1200), 460.0], [Vector3(1750, 140, 1500), 400.0],
	]
	var bird_mat := _mat(Color(0.16, 0.18, 0.24), 0.8)
	var belly_mat := _mat(Color(0.94, 0.94, 0.96), 0.8)
	for flock in flocks:
		for i in range(9):
			var bird := Node3D.new()
			var body := CapsuleMesh.new()
			body.radius = 0.32
			body.height = 1.7
			body.material = belly_mat
			var body_mi := MeshInstance3D.new()
			body_mi.mesh = body
			body_mi.rotation_degrees = Vector3(90, 0, 0)
			bird.add_child(body_mi)
			_sphere(bird, Vector3(0, 0.18, -0.85), 0.30, bird_mat)
			var wings: Array = []
			for side in [-1.0, 1.0]:
				var wing := Node3D.new()
				wing.position = Vector3(side * 0.25, 0.22, 0)
				_box(wing, Vector3(side * 1.35, 0, 0.1), Vector3(2.7, 0.07, 0.85), bird_mat)
				bird.add_child(wing)
				wings.append(wing)
			add_child(bird)
			birds.append([bird, flock[0] + Vector3(rng.randf_range(-60, 60), rng.randf_range(-18, 26), rng.randf_range(-60, 60)),
				flock[1] + rng.randf_range(-70.0, 70.0), rng.randf() * TAU,
				(0.10 if rng.randf() < 0.5 else -0.10) * rng.randf_range(0.8, 1.25), wings[0], wings[1]])


# ---------------------------------------------------------------- região metropolitana
func _build_metro() -> void:
	# Milhares de casas/prédios da RMR em duas MultiMesh (leve p/ celular):
	# Jaboatão, Paulista, Camaragibe, São Lourenço, Moreno, Abreu e Lima...
	var rng := RandomNumberGenerator.new()
	rng.seed = 1357
	var districts := [
		# centro x, z, raio x, raio z, altura máx, passo
		[-250.0, 1650.0, 720.0, 450.0, 30.0, 36.0],   # Jaboatão dos Guararapes
		[350.0, -1750.0, 580.0, 400.0, 34.0, 36.0],   # Paulista
		[-1250.0, -150.0, 450.0, 550.0, 20.0, 38.0],  # Camaragibe
		[-1650.0, -750.0, 400.0, 440.0, 18.0, 40.0],  # São Lourenço da Mata
		[-1500.0, 900.0, 390.0, 390.0, 16.0, 42.0],   # Moreno
		[150.0, -2450.0, 480.0, 330.0, 20.0, 40.0],   # Abreu e Lima / Igarassu
		[120.0, 500.0, 780.0, 780.0, 24.0, 44.0],     # miolo do Recife (preenche vazios)
		[650.0, -900.0, 320.0, 420.0, 22.0, 40.0],    # Olinda / Rio Doce
	]
	var transforms: Array = []
	var colors: Array = []
	var tints := [Color(0.96, 0.93, 0.88), Color(0.88, 0.80, 0.70), Color(0.80, 0.85, 0.90),
		Color(0.95, 0.82, 0.68), Color(0.85, 0.88, 0.82), Color(0.92, 0.76, 0.72)]
	for d in districts:
		var x: float = d[0] - d[2]
		while x < d[0] + d[2]:
			var z: float = d[1] - d[3]
			while z < d[1] + d[3]:
				z += d[5]
				var px := x + rng.randf_range(-9.0, 9.0)
				var pz := z + rng.randf_range(-9.0, 9.0)
				var falloff := Vector2((px - d[0]) / d[2], (pz - d[1]) / d[3]).length()
				if falloff > 1.0 or rng.randf() < falloff * 0.55:
					continue
				if px > 640.0 and pz > 220.0 and pz < 1560.0:
					continue # Boa Viagem já tem as torres
				if px > 790.0 and pz > -640.0 and pz < -120.0:
					continue # Recife Antigo
				if Vector2(px + 380.0, pz - 980.0).length() < 430.0:
					continue # aeroporto
				var gy := terrain_height(px, pz)
				if gy < 6.5 or gy > 72.0:
					continue
				var height := rng.randf_range(7.0, d[4]) * (1.15 - falloff * 0.5)
				var w := rng.randf_range(17.0, 27.0)
				transforms.append([px, gy, pz, w, height, rng.randf_range(0.0, TAU)])
				colors.append(tints[rng.randi() % tints.size()])
			x += d[5]
	var count := transforms.size()
	if count == 0:
		return
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(1, 1, 1)
	body_mesh.material = _facade_texture(Color(0.94, 0.92, 0.90), Color(0.18, 0.30, 0.44), 99)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = body_mesh
	mm.instance_count = count
	var roof_mesh := BoxMesh.new()
	roof_mesh.size = Vector3(1, 1, 1)
	roof_mesh.material = _mat(Color(0.42, 0.30, 0.24), 0.9)
	var mm_roof := MultiMesh.new()
	mm_roof.transform_format = MultiMesh.TRANSFORM_3D
	mm_roof.mesh = roof_mesh
	mm_roof.instance_count = count
	for i in range(count):
		var t: Array = transforms[i]
		var basis := Basis(Vector3.UP, t[5]).scaled(Vector3(t[3], t[4], t[3]))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(t[0], t[1] + t[4] * 0.5 - 0.5, t[2])))
		mm.set_instance_color(i, colors[i])
		var roof_basis := Basis(Vector3.UP, t[5]).scaled(Vector3(t[3] + 1.6, 1.5, t[3] + 1.6))
		mm_roof.set_instance_transform(i, Transform3D(roof_basis, Vector3(t[0], t[1] + t[4] + 0.2, t[2])))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	var mmi_roof := MultiMeshInstance3D.new()
	mmi_roof.multimesh = mm_roof
	add_child(mmi_roof)


func _make_wind_sound() -> AudioStreamWAV:
	# Vento: ruído filtrado em loop (volume sobe com a velocidade)
	var mix_rate := 22050
	var frames := mix_rate * 3
	var data := PackedByteArray()
	data.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lp := 0.0
	var samples: Array = []
	for i in range(frames):
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.045)
		samples.append(lp)
	for i in range(frames):
		var fade := 1.0
		if i < 2205:
			fade = float(i) / 2205.0
		elif i > frames - 2205:
			fade = float(frames - i) / 2205.0
		var v: float = lerpf(samples[i], samples[(i + frames / 2) % frames], 1.0 - fade) * 1.5
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 22000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = mix_rate
	stream.stereo = false
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = frames
	return stream


func _update_engine_audio(delta: float) -> void:
	# Pressão sonora contínua: motor responde ao acelerador e à aceleração,
	# vento cresce com a velocidade, tremida na corrida de decolagem.
	if delta > 0.0:
		var accel := (speed - prev_speed) / delta
		accel_smooth = lerpf(accel_smooth, accel, 1.0 - exp(-2.5 * delta))
	prev_speed = speed
	var motor := get_node_or_null("Motor") as AudioStreamPlayer
	if motor:
		var target_pitch := 0.66 + throttle * 0.85 + clampf(accel_smooth * 0.012, -0.08, 0.14)
		motor.pitch_scale = lerpf(motor.pitch_scale, target_pitch, 1.0 - exp(-3.0 * delta))
		var target_vol := -21.0 + throttle * 11.0 + clampf(accel_smooth * 0.35, -2.0, 3.5)
		if on_ground and speed > 12.0:
			target_vol += clampf((speed - 12.0) * 0.09, 0.0, 3.0)
		if crashed:
			target_vol = -40.0
		motor.volume_db = lerpf(motor.volume_db, target_vol, 1.0 - exp(-3.0 * delta))
	if exhaust_smoke:
		var intensity := clampf((throttle * 0.75 + speed / 130.0 - 0.12), 0.0, 1.0)
		exhaust_smoke.amount_ratio = 0.15 + intensity * 0.85
		exhaust_smoke.emitting = not crashed and intensity > 0.03
	var wind := get_node_or_null("Vento") as AudioStreamPlayer
	if wind:
		var wind_vol := -38.0 + clampf(speed * 0.34, 0.0, 26.0)
		if on_ground:
			wind_vol -= 7.0
		if crashed:
			wind_vol = -44.0
		wind.volume_db = lerpf(wind.volume_db, wind_vol, 1.0 - exp(-2.0 * delta))
		wind.pitch_scale = 0.75 + clampf(speed * 0.006, 0.0, 0.65)


# ---------------------------------------------------------------- perfil e configurações
func _load_stats() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://perfil.cfg") == OK:
		for key in stats.keys():
			stats[key] = cfg.get_value("perfil", key, stats[key])


func _save_stats() -> void:
	var cfg := ConfigFile.new()
	for key in stats.keys():
		cfg.set_value("perfil", key, stats[key])
	cfg.save("user://perfil.cfg")


func _toggle_profile(root: Control) -> void:
	if profile_panel and is_instance_valid(profile_panel):
		profile_panel.queue_free()
		profile_panel = null
		return
	profile_panel = Panel.new()
	profile_panel.set_anchors_preset(Control.PRESET_CENTER)
	profile_panel.position = Vector2(-330, -300)
	profile_panel.size = Vector2(660, 600)
	profile_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.11, 0.20, 0.96), 26))
	root.add_child(profile_panel)
	var title := Label.new()
	title.text = "⚙  Perfil e configurações"
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.position = Vector2(36, 26)
	profile_panel.add_child(title)
	profile_label = Label.new()
	profile_label.add_theme_font_size_override("font_size", 27)
	profile_label.add_theme_color_override("font_color", Color(0.88, 0.93, 1.0))
	profile_label.position = Vector2(36, 92)
	profile_panel.add_child(profile_label)
	_refresh_profile()
	var y := 392.0
	for entry in [["🔊 Som: ", "sound"], ["🌤️ Sombras: ", "shadows"]]:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(280, 62)
		btn.position = Vector2(36 if entry[1] == "sound" else 344, y)
		btn.add_theme_font_size_override("font_size", 25)
		btn.add_theme_stylebox_override("normal", _panel_style(Color(0.10, 0.24, 0.40, 0.95), 16))
		btn.text = entry[0] + ("LIGADO" if bool(stats[entry[1]]) else "DESLIGADO")
		var key: String = entry[1]
		btn.pressed.connect(func() -> void:
			stats[key] = not bool(stats[key])
			btn.text = entry[0] + ("LIGADO" if bool(stats[key]) else "DESLIGADO")
			_apply_settings()
			_save_stats())
		profile_panel.add_child(btn)
	var update_btn := Button.new()
	update_btn.text = "🔄 VERIFICAR ATUALIZAÇÃO"
	update_btn.custom_minimum_size = Vector2(588, 62)
	update_btn.position = Vector2(36, 470)
	update_btn.add_theme_font_size_override("font_size", 27)
	update_btn.add_theme_stylebox_override("normal", _panel_style(Color(0.85, 0.55, 0.10, 0.95), 16))
	update_btn.pressed.connect(func() -> void:
		_show_message("🔄 Verificando atualização…")
		_force_update_check())
	profile_panel.add_child(update_btn)
	var close_btn := Button.new()
	close_btn.text = "FECHAR"
	close_btn.custom_minimum_size = Vector2(588, 56)
	close_btn.position = Vector2(36, 540)
	close_btn.add_theme_font_size_override("font_size", 28)
	close_btn.add_theme_stylebox_override("normal", _panel_style(Color(0.10, 0.55, 0.28, 0.95), 16))
	close_btn.pressed.connect(func() -> void:
		profile_panel.queue_free()
		profile_panel = null)
	profile_panel.add_child(close_btn)


func _refresh_profile() -> void:
	if not profile_label:
		return
	var secs := int(float(stats["flight_seconds"]))
	var hours := secs / 3600
	var mins := (secs % 3600) / 60
	profile_label.text = "Versão do jogo: v%s\nHoras de voo: %dh %02dmin\nVoos: %d   ·   Pousos: %d   ·   Quedas: %d\nLugares descobertos: %d de %d\n★ Pontos: %d\nAltitude máxima: %d m\nVelocidade máxima: %d km/h" % [
		APP_VERSION, hours, mins, int(stats["flights"]), int(stats["landings"]),
		int(stats["crashes"]), discovered.size(), PLACES.size(), score,
		int(float(stats["max_altitude"])), int(float(stats["max_speed"]))]


func _apply_settings() -> void:
	AudioServer.set_bus_mute(0, not bool(stats["sound"]))
	for node in get_children():
		if node is DirectionalLight3D:
			(node as DirectionalLight3D).shadow_enabled = bool(stats["shadows"])


# ---------------------------------------------------------------- ruas reais (OpenStreetMap)
func _build_real_roads() -> void:
	# Malha viária real do Recife e região (dados OpenStreetMap),
	# ajustada à escala do jogo e desenhada como uma malha única.
	var text := FileAccess.get_file_as_string("res://assets/ruas-recife.txt")
	if text.is_empty():
		return
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var asphalt := Color(0.13, 0.13, 0.15)
	var avenue := Color(0.17, 0.17, 0.19)
	for line in text.split("\n"):
		if line.length() < 8:
			continue
		var parts := line.split(" ")
		var width := float(parts[0]) * 0.5
		var pts: Array = []
		for i in range(1, parts.size()):
			var xy := parts[i].split(",")
			if xy.size() == 2:
				pts.append(Vector2(float(xy[0]), float(xy[1])))
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var ha := terrain_height(a.x, a.y)
			var hb := terrain_height(b.x, b.y)
			if ha < 1.5 or hb < 1.5:
				continue
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x) * width
			var base := verts.size()
			verts.append(Vector3(a.x - side.x, ha + 0.75, a.y - side.y))
			verts.append(Vector3(a.x + side.x, ha + 0.75, a.y + side.y))
			verts.append(Vector3(b.x - side.x, hb + 0.75, b.y - side.y))
			verts.append(Vector3(b.x + side.x, hb + 0.75, b.y + side.y))
			for k in range(4):
				normals.append(Vector3.UP)
				colors.append(avenue if width > 7.0 else asphalt)
			indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.95
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = "RuasReaisOSM"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ---------------------------------------------------------------- prédios ao longo das ruas reais
func _build_street_buildings() -> void:
	# Ideia do Alef: casas/prédios nas laterais das ruas reais (OSM),
	# em MultiMesh para não pesar no celular.
	var text := FileAccess.get_file_as_string("res://assets/ruas-recife.txt")
	if text.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 60606
	var transforms: Array = []
	var colors: Array = []
	var tints := [Color(0.92, 0.86, 0.76), Color(0.85, 0.72, 0.60), Color(0.74, 0.82, 0.90),
		Color(0.94, 0.94, 0.95), Color(0.88, 0.76, 0.70), Color(0.80, 0.88, 0.80)]
	for line in text.split("\n"):
		if transforms.size() >= 2600:
			break
		if line.length() < 8:
			continue
		var parts := line.split(" ")
		var width := float(parts[0])
		var pts: Array = []
		for i in range(1, parts.size()):
			var xy := parts[i].split(",")
			if xy.size() == 2:
				pts.append(Vector2(float(xy[0]), float(xy[1])))
		for i in range(pts.size() - 1):
			if rng.randf() > 0.55:
				continue
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var mid := (a + b) * 0.5
			var dir := (b - a).normalized()
			var right := Vector2(-dir.y, dir.x)
			for side in [-1.0, 1.0]:
				if transforms.size() >= 2600 or rng.randf() > 0.72:
					continue
				var pos2: Vector2 = mid + right * side * (width * 0.5 + rng.randf_range(11.0, 17.0))
				if pos2.x > 800.0 and pos2.y > 220.0 and pos2.y < 1560.0:
					continue # torres de Boa Viagem já existem
				if Vector2(pos2.x + 380.0, pos2.y - 980.0).length() < 420.0:
					continue # aeroporto
				var gy := terrain_height(pos2.x, pos2.y)
				if gy < 6.5 or gy > 70.0:
					continue
				var center_dist := minf(Vector2(pos2.x - 700.0, pos2.y + 200.0).length(),
					Vector2(pos2.x - 850.0, pos2.y - 700.0).length())
				var height := rng.randf_range(8.0, 26.0)
				if center_dist < 520.0:
					height *= rng.randf_range(1.3, 2.3)
				var w := rng.randf_range(15.0, 24.0)
				transforms.append([pos2.x, gy, pos2.y, w, height, atan2(dir.x, dir.y)])
				_register_building(pos2.x, pos2.y, w * 0.55, gy + height)
				colors.append(tints[rng.randi() % tints.size()])
	if transforms.is_empty():
		return
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(1, 1, 1)
	body_mesh.material = _facade_texture(Color(0.95, 0.93, 0.91), Color(0.16, 0.28, 0.42), 55)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = body_mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		var t: Array = transforms[i]
		var basis := Basis(Vector3.UP, t[5]).scaled(Vector3(t[3], t[4], t[3]))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(t[0], t[1] + t[4] * 0.5 - 0.5, t[2])))
		mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)


func _force_update_check() -> void:
	# Checagem manual pelo botão do CONFIG: ignora cache e limites,
	# consulta o version.txt direto e avisa o resultado.
	force_check_feedback = true
	var http := HTTPRequest.new()
	http.timeout = 12.0
	add_child(http)
	http.request_completed.connect(func(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
		_on_update_check_completed(result, code, headers, body)
		http.queue_free())
	var err := http.request("https://raw.githubusercontent.com/%s/main/version.txt?nocache=%d" % [GITHUB_REPO, Time.get_unix_time_from_system()],
		["User-Agent: CeuLivre3D-Android"])
	if err != OK:
		force_check_feedback = false
		_show_message("⚠️ Não consegui verificar agora. Confira a internet e tente de novo.")


# ---------------------------------------------------------------- Caruaru + GPS
func _build_caruaru() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 232232
	var city := Node3D.new()
	city.name = "Caruaru"
	add_child(city)
	var palettes := [
		_facade_texture(Color(0.93, 0.88, 0.78), Color(0.18, 0.30, 0.44), 71),
		_facade_texture(Color(0.88, 0.76, 0.62), Color(0.14, 0.26, 0.40), 72),
		_facade_texture(Color(0.82, 0.86, 0.90), Color(0.12, 0.24, 0.40), 73),
	]
	var roof_mat := _mat(Color(0.55, 0.32, 0.22), 0.85)
	# BR-232 ligando Recife a Caruaru
	_road_ribbon(city, [Vector3(-500, 0, 500), Vector3(-2200, 0, 420), Vector3(-4200, 0, 380),
		Vector3(-5800, 0, 400), Vector3(-6800, 0, 400)], 18.0, _mat(Color(0.15, 0.15, 0.17), 0.95))
	# Placas da BR-232 ao longo da estrada
	for t in [0.15, 0.38, 0.62, 0.85]:
		var px := lerpf(-500.0, -6600.0, t)
		var pz := lerpf(500.0, 400.0, t) + 16.0
		var py := terrain_height(px, pz)
		_cylinder(city, Vector3(px, py + 4.5, pz), 0.35, 0.35, 9.0, _mat(Color(0.55, 0.57, 0.60), 0.6))
		_box(city, Vector3(px, py + 10.5, pz), Vector3(13, 6.5, 0.6), _mat(Color(0.08, 0.42, 0.24), 0.6))
		_box(city, Vector3(px, py + 10.5, pz - 0.35), Vector3(10.5, 4.2, 0.2), _mat(Color(0.96, 0.96, 0.94), 0.6))
	# Grade urbana de Caruaru
	for gx in range(9):
		for gz in range(9):
			if rng.randf() < 0.22:
				continue
			var x := -7000.0 + (gx - 4) * 78.0 + rng.randf_range(-8, 8)
			var z := 400.0 + (gz - 4) * 78.0 + rng.randf_range(-8, 8)
			var gy := terrain_height(x, z)
			var center := Vector2(x + 7000.0, z - 400.0).length()
			var height := rng.randf_range(10.0, 30.0) * (1.5 if center < 190.0 else 1.0)
			var w := rng.randf_range(26.0, 42.0)
			_box(city, Vector3(x, gy + height * 0.5, z), Vector3(w, height, w),
				palettes[rng.randi() % palettes.size()])
			_box(city, Vector3(x, gy + height + 1.0, z), Vector3(w + 2.0, 2.0, w + 2.0), roof_mat)
	# Feira de Caruaru: galpões baixos e coloridos
	var feira_colors := [Color(0.92, 0.45, 0.20), Color(0.20, 0.55, 0.85), Color(0.95, 0.78, 0.20), Color(0.30, 0.72, 0.42)]
	for i in range(10):
		_box(city, Vector3(-7170.0 + (i % 5) * 52.0, terrain_height(-7170.0, 170.0) + 6.0, 170.0 + (i / 5) * 46.0),
			Vector3(44, 12, 36), _mat(feira_colors[i % 4], 0.8))
	# Morro Bom Jesus com capela no topo
	var morro_y := terrain_height(-6830.0, 610.0)
	_cylinder(city, Vector3(-6830, morro_y + 26.0, 560), 38.0, 95.0, 52.0, _mat(Color(0.30, 0.46, 0.24), 0.95), Vector3.ZERO, 20)
	_box(city, Vector3(-6830, morro_y + 58.0, 560), Vector3(22, 13, 30), _mat(Color(0.96, 0.94, 0.90), 0.7))
	_box(city, Vector3(-6830, morro_y + 72.0, 548), Vector3(9, 20, 9), _mat(Color(0.96, 0.94, 0.90), 0.7))
	_cylinder(city, Vector3(-6830, morro_y + 86.0, 548), 0.4, 7.0, 9.0, roof_mat, Vector3.ZERO, 4)
	# Alto do Moura: casinhas de artesãos
	for i in range(16):
		var x := -7270.0 + rng.randf_range(-70.0, 70.0)
		var z := 670.0 + rng.randf_range(-60.0, 60.0)
		var gy := terrain_height(x, z)
		_box(city, Vector3(x, gy + 5.0, z), Vector3(20, 10, 20),
			_mat(feira_colors[rng.randi() % 4], 0.85))
		_box(city, Vector3(x, gy + 11.0, z), Vector3(22, 2.0, 22), roof_mat)


func _cycle_gps() -> void:
	gps_index += 1
	if gps_index >= GPS_DESTINATIONS.size():
		gps_index = -1
		if gps_line:
			gps_line.visible = false
		if gps_beacon:
			gps_beacon.visible = false
		_show_message("🧭 GPS desligado")
		return
	var dest: Array = GPS_DESTINATIONS[gps_index]
	gps_total_game = maxf(Vector2(plane.global_position.x - float(dest[1]),
		plane.global_position.z - float(dest[2])).length(), 1.0)
	var recife_game := Vector2(-380.0 - float(dest[1]), 980.0 - float(dest[2])).length()
	var real_km: float = GPS_REAL_KM.get(dest[0], 50.0)
	gps_total_real_km = real_km * gps_total_game / maxf(recife_game, 1.0)
	_show_message("🧭 Rota para %s · %.0f km" % [dest[0], gps_total_real_km])
	if not gps_beacon:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 26.0
		cyl.bottom_radius = 26.0
		cyl.height = 700.0
		cyl.radial_segments = 20
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.62, 0.25, 0.95, 0.30)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
		mat.no_depth_test = true
		cyl.material = mat
		gps_beacon = MeshInstance3D.new()
		gps_beacon.mesh = cyl
		gps_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(gps_beacon)
	gps_beacon.visible = true
	gps_beacon.position = Vector3(dest[1], 360.0, dest[2])
	if gps_line:
		gps_line.visible = true


# ---------------------------------------------------------------- colisão e cidades de PE
func _register_building(x: float, z: float, half: float, top: float) -> void:
	var key := Vector2i(int(floor(x / 120.0)), int(floor(z / 120.0)))
	if not building_grid.has(key):
		building_grid[key] = []
	building_grid[key].append(Vector4(x, z, half, top))


func _hits_building(pos: Vector3) -> bool:
	var cx := int(floor(pos.x / 120.0))
	var cz := int(floor(pos.z / 120.0))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := Vector2i(cx + dx, cz + dz)
			if not building_grid.has(key):
				continue
			for b in building_grid[key]:
				if pos.y < b.w and absf(pos.x - b.x) < b.z and absf(pos.z - b.y) < b.z:
					return true
	return false


func _build_pernambuco() -> void:
	# Cidades de Pernambuco nas proporções geográficas (oeste = Sertão,
	# sul = Garanhuns, noroeste = Petrolina), escala comprimida p/ o jogo.
	var rng := RandomNumberGenerator.new()
	rng.seed = 818181
	var root := Node3D.new()
	root.name = "Pernambuco"
	add_child(root)
	var palettes := [
		_facade_texture(Color(0.93, 0.88, 0.78), Color(0.18, 0.30, 0.44), 81),
		_facade_texture(Color(0.88, 0.80, 0.68), Color(0.14, 0.26, 0.40), 82),
	]
	var cities := [
		[-5200.0, 6800.0, 7], # Garanhuns (sul)
		[-9800.0, 2600.0, 6], # Arcoverde
		[-11200.0, -600.0, 6], # Serra Talhada
		[-11800.0, -6800.0, 8], # Petrolina (noroeste)
	]
	for c in cities:
		for gx in range(int(c[2])):
			for gz in range(int(c[2])):
				if rng.randf() < 0.3:
					continue
				var x: float = c[0] + (gx - c[2] * 0.5) * 72.0 + rng.randf_range(-8, 8)
				var z: float = c[1] + (gz - c[2] * 0.5) * 72.0 + rng.randf_range(-8, 8)
				var gy := terrain_height(x, z)
				if gy < 2.0:
					continue
				var height := rng.randf_range(9.0, 26.0)
				var w := rng.randf_range(24.0, 40.0)
				_box(root, Vector3(x, gy + height * 0.5, z), Vector3(w, height, w),
					palettes[rng.randi() % palettes.size()])
	# Rodovias ligando o estado
	var road := _mat(Color(0.15, 0.15, 0.17), 0.95)
	_road_ribbon(root, [Vector3(-6900, 0, 500), Vector3(-6200, 0, 3400),
		Vector3(-5200, 0, 6700)], 15.0, road) # BR-423 Caruaru-Garanhuns
	_road_ribbon(root, [Vector3(-7100, 0, 400), Vector3(-8500, 0, 1500),
		Vector3(-9700, 0, 2500)], 15.0, road) # BR-232 Caruaru-Arcoverde
	_road_ribbon(root, [Vector3(-9800, 0, 2600), Vector3(-10600, 0, 900),
		Vector3(-11200, 0, -600), Vector3(-11500, 0, -3800),
		Vector3(-11800, 0, -6700)], 15.0, road) # Sertão/Petrolina


func _apply_streaming() -> void:
	# Streaming: só renderiza o que está perto (ideia do Alef)
	for node in get_children():
		_stream_node(node)


func _stream_node(node: Node) -> void:
	if node is MeshInstance3D and node != plane:
		var mi := node as MeshInstance3D
		if mi.name != "Mar" and mi.mesh is not PlaneMesh and mi.get_aabb().size.x < 1500.0:
			mi.visibility_range_end = 1900.0
			mi.visibility_range_end_margin = 250.0
	for child in node.get_children():
		if child != plane:
			_stream_node(child)


func _toggle_gps_panel(root: Control) -> void:
	if gps_panel and gps_panel.visible:
		gps_panel.visible = false
		return
	if not gps_panel:
		gps_panel = Panel.new()
		gps_panel.set_anchors_preset(Control.PRESET_CENTER)
		gps_panel.position = Vector2(-330, -260)
		gps_panel.size = Vector2(660, 520)
		gps_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.10, 0.20, 0.94), 22))
		root.add_child(gps_panel)
		_hud_label(gps_panel, "🧭 Para onde você vai?", 30, Vector2(36, 18))
		var y := 70.0
		for i in range(GPS_DESTINATIONS.size()):
			var idx := i
			var btn := Button.new()
			btn.text = "📍 " + str(GPS_DESTINATIONS[i][0])
			btn.position = Vector2(24 + (i % 2) * 316, 70 + int(i / 2) * 62)
			btn.size = Vector2(300, 52)
			btn.custom_minimum_size = Vector2(300, 52)
			btn.add_theme_font_size_override("font_size", 23)
			btn.pressed.connect(func() -> void:
				gps_index = idx - 1
				_cycle_gps()
				gps_panel.visible = false)
			gps_panel.add_child(btn)
		var off := Button.new()
		off.text = "✖ Desligar GPS"
		off.position = Vector2(180, 452)
		off.size = Vector2(300, 52)
		off.custom_minimum_size = Vector2(300, 52)
		off.add_theme_font_size_override("font_size", 24)
		off.pressed.connect(func() -> void:
			gps_index = GPS_DESTINATIONS.size() - 1
			_cycle_gps()
			gps_panel.visible = false)
		gps_panel.add_child(off)
	gps_panel.visible = true


func _build_interior_airports() -> void:
	# Pistas no interior (pedido do Alef: chegou e não tinha onde pousar!)
	var spots := [
		[-6400.0, 400.0], [-9200.0, 2600.0], [-10600.0, -600.0],
		[-11200.0, -6800.0], [-4600.0, 6800.0],
	]
	for spot in spots:
		var ap := Node3D.new()
		add_child(ap)
		var gy := terrain_height(spot[0], spot[1])
		_box(ap, Vector3(spot[0], gy + 0.4, spot[1]), Vector3(46, 0.8, 760),
			_mat(Color(0.20, 0.20, 0.22), 0.9))
		_box(ap, Vector3(spot[0], gy + 0.85, spot[1]), Vector3(2.2, 0.1, 700),
			_mat(Color(0.95, 0.95, 0.95), 0.7))
		for i in range(10):
			_box(ap, Vector3(spot[0], gy + 0.9, spot[1] - 320.0 + i * 70.0),
				Vector3(16, 0.1, 3.0), _mat(Color(0.95, 0.85, 0.15), 0.7))
		_box(ap, Vector3(spot[0] + 90.0, gy + 7.0, spot[1]), Vector3(60, 14, 90),
			_facade_texture(Color(0.88, 0.86, 0.82), Color(0.18, 0.32, 0.48), 91))
		_cylinder(ap, Vector3(spot[0] + 150.0, gy + 22.0, spot[1] - 80.0),
			2.0, 2.8, 44.0, _mat(Color(0.92, 0.92, 0.94), 0.6))
		_sphere(ap, Vector3(spot[0] + 150.0, gy + 46.0, spot[1] - 80.0), 3.4,
			_emissive(Color(1, 0.35, 0.25), Color(1, 0.25, 0.15), 2.0))


func _build_external_terrains() -> void:
	# Terrenos externos (vinish.dev, CC BY 4.0), otimizados para celular
	_place_glb("res://assets/ilha.b64", Vector3(5400, -6, -5600), 2.3)
	_place_glb("res://assets/campos.b64", Vector3(-5400, 30, 2100), 2.6)


func _place_glb(path: String, pos: Vector3, scl: float) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var bytes := Marshalls.base64_to_raw(FileAccess.get_file_as_string(path).strip_edges())
	if doc.append_from_buffer(bytes, "", state) != OK:
		return
	var node := doc.generate_scene(state)
	if node == null:
		return
	node.position = pos
	node.scale = Vector3.ONE * scl
	add_child(node)


func _build_parked_planes() -> void:
	# Aviões estacionados (modelos CC0 zuujis-cc0)
	_place_glb_rot("res://assets/a320.b64", Vector3(-300, 12.2, 900), 1.0, 0.5)
	_place_glb_rot("res://assets/c208b.b64", Vector3(-300, 10.8, 1080), 1.0, -0.4)
	_place_glb_rot("res://assets/c208b.b64", Vector3(-6330, 38.2, 330), 1.0, 0.9)
	_place_glb_rot("res://assets/c208b.b64", Vector3(-11130, 38.2, -6870), 1.0, 2.2)


func _place_glb_rot(path: String, pos: Vector3, scl: float, rot_y: float) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var bytes := Marshalls.base64_to_raw(FileAccess.get_file_as_string(path).strip_edges())
	if doc.append_from_buffer(bytes, "", state) != OK:
		return
	var node := doc.generate_scene(state)
	if node == null:
		return
	node.position = pos
	node.scale = Vector3.ONE * scl
	node.rotation.y = rot_y
	add_child(node)


func _build_kenney_props() -> void:
	# Modelos Kenney (CC0): palmeiras na orla, árvores, prédio e carros
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in range(46):
		var z := 250.0 + i * 26.0
		_place_glb_rot("res://assets/kenney-tree_palmTall.b64",
			Vector3(1015.0 + rng.randf_range(-14.0, 14.0), 3.0, z), 7.0, rng.randf() * TAU)
	for i in range(60):
		var x := rng.randf_range(-1600.0, 700.0)
		var z := rng.randf_range(-1600.0, 1600.0)
		if terrain_height(x, z) > 4.0:
			_place_glb_rot("res://assets/kenney-tree_simple.b64",
				Vector3(x, terrain_height(x, z), z), rng.randf_range(6.0, 10.0), rng.randf() * TAU)
	_place_glb_rot("res://assets/kenney-building-skyscraper-a.b64", Vector3(760, 4, -180), 26.0, 0.3)
	for i in range(14):
		_place_glb_rot("res://assets/kenney-sedan.b64" if i % 2 == 0 else "res://assets/kenney-taxi.b64",
			Vector3(-250.0 + (i % 7) * 16.0, 9.2, 820.0 + int(i / 7) * 22.0), 2.2, PI / 2.0)


var challenge_panel: Panel


func _toggle_challenge_panel(root: Control) -> void:
	if challenge_panel and challenge_panel.visible:
		challenge_panel.visible = false
		return
	if not challenge_panel:
		challenge_panel = Panel.new()
		challenge_panel.set_anchors_preset(Control.PRESET_CENTER)
		challenge_panel.position = Vector2(-300, -320)
		challenge_panel.size = Vector2(600, 730)
		challenge_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		challenge_panel.z_index = 50
		challenge_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.10, 0.20, 0.94), 22))
		root.add_child(challenge_panel)
		_hud_label(challenge_panel, "🏆 Escolha o desafio", 30, Vector2(36, 18))
		var options := [
			["⭕ Argolas douradas", func() -> void:
				challenge_active = true
				ring_index = 0
				for ring in rings:
					ring.visible = true
				_update_ring_highlight()
				_show_message("⭕ Desafio das argolas: passe por dentro dos anéis dourados!")],
			["🧭 Viagem Recife → Caruaru (130 km)", func() -> void:
				_set_gps_destination("Caruaru")
				_show_message("🧭 Desafio da viagem: chegue em Caruaru pelo GPS!")],
			["🛫 Decolar e pousar em outra cidade", func() -> void:
				_set_gps_destination("Garanhuns")
				_show_message("🛫 Desafio completo: decole do Recife e pouse com segurança em Garanhuns!")],
			["🧑‍🤝‍🧑 Transportar passageiros", func() -> void: _start_passenger_mission()],
			["⏱ Tempo de voo", func() -> void:
				_show_message("⏱ Desafio: fique o máximo de tempo no ar sem cair!")],
			["🎯 Pouso preciso no Recife", func() -> void:
				_set_gps_destination("Aeroporto do Recife")
				_show_message("🎯 Desafio: pouse com precisão na pista do Recife!")],
			["✖ Voo livre (sem desafio)", func() -> void:
				challenge_active = false
				for ring in rings:
					ring.visible = false
				_show_message("Voo livre: explore Pernambuco!")],
		]
		for i in range(options.size()):
			var btn := Button.new()
			btn.text = str(options[i][0])
			btn.position = Vector2(40, 76 + i * 92)
			btn.size = Vector2(520, 76)
			btn.custom_minimum_size = Vector2(520, 76)
			btn.add_theme_font_size_override("font_size", 26)
			var action: Callable = options[i][1]
			btn.pressed.connect(func() -> void:
				action.call()
				challenge_panel.visible = false)
			challenge_panel.add_child(btn)
	challenge_panel.visible = true
	challenge_panel.move_to_front()


func _set_gps_destination(dest_name: String) -> void:
	for i in range(GPS_DESTINATIONS.size()):
		if str(GPS_DESTINATIONS[i][0]) == dest_name:
			gps_index = i - 1
			_cycle_gps()
			return


func _build_airport_life() -> void:
	# Pessoas andando no pátio + caminhão de apoio (Kenney CC0)
	_place_glb_rot("res://assets/kenney-truck.b64", Vector3(-272, 9.4, 960), 2.4, 0.8)
	_place_glb_rot("res://assets/kenney-truck.b64", Vector3(-318, 9.4, 1120), 2.4, -1.9)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var shirt_colors := [Color(0.95, 0.55, 0.1), Color(0.15, 0.45, 0.9), Color(0.9, 0.85, 0.2)]
	for i in range(10):
		var person := Node3D.new()
		person.position = Vector3(rng.randf_range(-330.0, -240.0), 8.8, rng.randf_range(780.0, 1180.0))
		var shirt := _mat(shirt_colors[i % shirt_colors.size()], 0.8)
		_box(person, Vector3(0, 1.12, 0), Vector3(0.62, 0.85, 0.36), shirt)
		_sphere(person, Vector3(0, 1.82, 0), 0.27, _mat(Color(0.72, 0.52, 0.38), 0.7))
		var limbs: Array = []
		for side in [-1.0, 1.0]:
			var leg := Node3D.new()
			leg.position = Vector3(side * 0.16, 0.82, 0)
			_box(leg, Vector3(0, -0.40, 0), Vector3(0.24, 0.82, 0.26), _mat(Color(0.15, 0.15, 0.25), 0.85))
			person.add_child(leg)
			limbs.append(leg)
		for side in [-1.0, 1.0]:
			var arm := Node3D.new()
			arm.position = Vector3(side * 0.40, 1.48, 0)
			_box(arm, Vector3(0, -0.34, 0), Vector3(0.19, 0.72, 0.21), shirt)
			person.add_child(arm)
			limbs.append(arm)
		person.scale = Vector3.ONE * 1.3
		add_child(person)
		people.append([person, i % 2, (1.0 if i % 3 else -1.0) * rng.randf_range(2.0, 3.2),
			rng.randf() * TAU, limbs[0], limbs[1], limbs[2], limbs[3], 8.8])


var traffic_plane: Node3D
var traffic_t := 0.0
var tow_truck: Node3D
var sky_planes: Array = []
var runway_alert_cooldown := 0.0


func _load_glb_node(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var bytes := Marshalls.base64_to_raw(FileAccess.get_file_as_string(path).strip_edges())
	if doc.append_from_buffer(bytes, "", state) != OK:
		return null
	return doc.generate_scene(state)


func _build_air_traffic() -> void:
	traffic_plane = _load_glb_node("res://assets/c208b.b64")
	if traffic_plane:
		add_child(traffic_plane)
	tow_truck = _load_glb_node("res://assets/kenney-truck.b64")
	if tow_truck:
		tow_truck.scale = Vector3.ONE * 2.4
		add_child(tow_truck)
	for i in range(3):
		var sp := _load_glb_node("res://assets/a320.b64")
		if sp:
			sp.scale = Vector3.ONE * 1.6
			add_child(sp)
			sky_planes.append(sp)


func _update_traffic(delta: float) -> void:
	if not traffic_plane:
		return
	traffic_t = fmod(traffic_t + delta, 90.0)
	var t := traffic_t
	var pos: Vector3
	var heading := 0.0
	var pitch := 0.0
	if t < 18.0:  # corrida e decolagem rumo norte
		var k := t / 18.0
		pos = Vector3(-380, 11.0 + pow(maxf(0.0, k - 0.55) / 0.45, 2.0) * 130.0, 1300.0 - k * 1500.0)
		pitch = -0.18 * clampf((k - 0.55) / 0.45, 0.0, 1.0)
	elif t < 55.0:  # circuito ao redor do aeroporto
		var a := (t - 18.0) / 37.0 * TAU
		pos = Vector3(-380.0 + sin(a) * 1500.0, 150.0 + sin(a * 2.0) * 25.0, 300.0 - cos(a) * 1500.0)
		heading = a + PI / 2.0
	elif t < 72.0:  # aproximação e pouso
		var k := (t - 55.0) / 17.0
		pos = Vector3(-380, lerpf(150.0, 11.0, k * k), lerpf(2100.0, 1150.0, k))
		heading = PI
		pitch = 0.06
	else:  # taxiando de volta
		var k := (t - 72.0) / 18.0
		pos = Vector3(lerpf(-380.0, -300.0, k), 11.0, lerpf(1150.0, 1300.0, k))
		heading = PI + k * PI
	traffic_plane.position = pos
	traffic_plane.rotation = Vector3(pitch, heading, 0)
	# Alerta de pista ocupada (não impede pousar!)
	runway_alert_cooldown -= delta
	if plane and runway_alert_cooldown <= 0.0 and (t < 18.0 or (t >= 55.0 and t < 72.0)):
		var d := Vector2(plane.global_position.x + 380.0, plane.global_position.z - 980.0).length()
		if d < 900.0 and plane.global_position.y < 260.0 and not on_ground:
			_show_message("⚠️ Torre: pista ocupada, tráfego decolando/pousando! Pouse por sua conta e risco.")
			runway_alert_cooldown = 25.0
	if tow_truck:
		var a2 := elapsed * 0.07
		tow_truck.position = Vector3(-285.0 + sin(a2) * 55.0, 9.4, 980.0 + cos(a2) * 190.0)
		tow_truck.rotation.y = a2 + PI / 2.0
	for i in range(sky_planes.size()):
		var sp: Node3D = sky_planes[i]
		var a3 := elapsed * (0.008 + i * 0.003) + i * 2.1
		sp.position = Vector3(sin(a3) * (4200.0 + i * 1600.0), 520.0 + i * 130.0,
			cos(a3) * (4200.0 + i * 1600.0))
		sp.rotation.y = a3 + PI / 2.0


func _build_cockpit() -> void:
	# Painel da cabine (visível na câmera do piloto, com o bico na frente)
	if not plane:
		return
	var panel := _box(plane, Vector3(0, 0.55, -1.55), Vector3(1.7, 0.55, 0.18),
		_mat(Color(0.08, 0.09, 0.12), 0.6))
	panel.name = "CockpitPanel"
	for i in range(4):
		_cylinder(plane, Vector3(-0.55 + i * 0.37, 0.62, -1.64), 0.13, 0.13, 0.04,
			_emissive(Color(0.2, 0.8, 0.9), Color(0.1, 0.6, 0.8), 1.2))


func _airport_sign(parent: Node3D, text: String, pos: Vector3, size_px: int) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = size_px
	label.modulate = Color(1, 1, 1)
	label.outline_size = 12
	label.outline_modulate = Color(0.02, 0.15, 0.35)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = pos
	parent.add_child(label)


func _detailed_terminal(cx: float, cz: float, base_y: float, city: String, big: bool) -> void:
	var root := Node3D.new()
	root.position = Vector3(cx, base_y, cz)
	add_child(root)
	var w := 220.0 if big else 120.0
	var glass := _mat(Color(0.25, 0.55, 0.75), 0.15)
	var concrete := _mat(Color(0.88, 0.87, 0.84), 0.7)
	# Terminal com fachada de vidro
	_box(root, Vector3(0, 14, 0), Vector3(w, 28, 46), glass)
	_box(root, Vector3(0, 3, 0), Vector3(w + 8, 6, 54), concrete)
	# Telhado curvo (segmentos)
	for i in range(7):
		var k := (i - 3) / 3.0
		var seg := _box(root, Vector3(0, 30.0 + (1.0 - k * k) * 7.0, k * 30.0),
			Vector3(w + 16, 2.2, 11), _mat(Color(0.75, 0.78, 0.82), 0.35))
		seg.rotation.x = -k * 0.42
	# Fingers / jetways
	var fingers := 5 if big else 2
	for i in range(fingers):
		var fx := -w * 0.38 + i * (w * 0.76 / maxf(1.0, fingers - 1))
		_box(root, Vector3(fx, 9, -42), Vector3(7, 6, 42), concrete)
		_box(root, Vector3(fx, 6, -60), Vector3(9, 12, 8), glass)
	# Torre de controle
	var tx := w * 0.62
	_cylinder(root, Vector3(tx, 26, 10), 5.0, 7.0, 52, concrete)
	_cylinder(root, Vector3(tx, 56, 10), 10.0, 8.0, 9, glass)
	_cylinder(root, Vector3(tx, 62, 10), 11.0, 11.0, 2.5, _mat(Color(0.2, 0.2, 0.25), 0.6))
	_airport_sign(root, city, Vector3(0, 44, 0), 220 if big else 170)


func _build_detailed_airports() -> void:
	_place_glb_rot("res://assets/guararapes.b64", Vector3(-110, 8.6, 980), 0.55, 0.0)
	_airport_sign(self, "AEROPORTO DO RECIFE · GUARARAPES", Vector3(-110, 52, 980), 220)
	_detailed_terminal(-6180, 400, 36, "AEROPORTO DE CARUARU", false)
	_place_glb_rot("res://assets/petrolina-aero.b64", Vector3(-10980, 38.5, -6800), 0.8, 0.0)
	_airport_sign(self, "AEROPORTO DE PETROLINA", Vector3(-10980, 62, -6800), 170)
	_detailed_terminal(-4380, 6800, 36, "AEROPORTO DE GARANHUNS", false)
	_detailed_terminal(-8980, 2600, 36, "AEROPORTO DE ARCOVERDE", false)
	_detailed_terminal(-10380, -600, 36, "AEROPORTO DE SERRA TALHADA", false)


var hangar_panel: Panel
var plane_model_node: Node3D
var passenger_state := 0  # 0 nenhum, 1 embarcando, 2 voando, 3 desembarcando
var passenger_people: Array = []
var passenger_dest := Vector3.ZERO
var turbulence_t := 0.0


func _toggle_hangar_panel(root: Control) -> void:
	if hangar_panel and hangar_panel.visible:
		hangar_panel.visible = false
		return
	if not hangar_panel:
		hangar_panel = Panel.new()
		hangar_panel.set_anchors_preset(Control.PRESET_CENTER)
		hangar_panel.position = Vector2(-300, -260)
		hangar_panel.size = Vector2(600, 520)
		hangar_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		hangar_panel.z_index = 50
		hangar_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.10, 0.20, 0.94), 22))
		root.add_child(hangar_panel)
		_hud_label(hangar_panel, "✈ Escolha seu avião", 30, Vector2(36, 18))
		var options := [
			["🛩 Esportivo", ""], ["🛫 Cessna Caravan", "res://assets/c208b.b64"],
			["✈ Airbus A320", "res://assets/a320.b64"], ["✈ Boeing 737", "res://assets/b738.b64"],
			["🚀 Concorde", "res://assets/concorde.b64"], ["🛩 Jato executivo G650", "res://assets/g650.b64"],
			["🛩 Caça F-16", "res://assets/f16.b64"], ["🛩 Spitfire clássico", "res://assets/spitfire.b64"],
		]
		for i in range(options.size()):
			var btn := Button.new()
			btn.text = str(options[i][0])
			btn.position = Vector2(28 + (i % 2) * 282, 86 + (i / 2) * 104)
			btn.size = Vector2(262, 90)
			btn.custom_minimum_size = Vector2(262, 90)
			btn.add_theme_font_size_override("font_size", 23)
			var path := str(options[i][1])
			btn.pressed.connect(func() -> void:
				_set_plane_model(path)
				hangar_panel.visible = false)
			hangar_panel.add_child(btn)
	hangar_panel.visible = true
	hangar_panel.move_to_front()


func _set_plane_model(path: String) -> void:
	if plane_model_node:
		plane_model_node.queue_free()
		plane_model_node = null
	for child in plane.get_children():
		child.visible = path == ""
	if path == "":
		_show_message("🛩 Avião esportivo selecionado!")
		return
	plane_model_node = _load_glb_node(path)
	if plane_model_node:
		var scales := {"a320": 0.55, "b738": 0.55, "concorde": 0.5, "g650": 0.7, "f16": 0.8, "spitfire": 0.9, "c208b": 0.85}
		var scl := 0.85
		for k in scales:
			if path.contains(k):
				scl = scales[k]
		plane_model_node.scale = Vector3.ONE * scl
		plane_model_node.rotation.y = 0.0
		plane.add_child(plane_model_node)
		_show_message("✈ Novo avião na pista! Acelere o MOTOR.")


var bean_meshes: Array = []
var bean_counter := 0


func _bean_mesh(index: int) -> Mesh:
	if bean_meshes.is_empty():
		for name in ["bean-female", "bean-town-female", "bean-cowboy", "bean-cop"]:
			var bytes := Marshalls.base64_to_raw(FileAccess.get_file_as_string("res://assets/" + name + ".b64").strip_edges())
			var path: String = "user://" + name + ".res"
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(bytes)
			f.close()
			bean_meshes.append(ResourceLoader.load(path))
	return bean_meshes[index % bean_meshes.size()]


func _spawn_passenger(pos: Vector3, color: Color) -> Node3D:
	var person := Node3D.new()
	person.position = pos
	# Personagem de verdade (Synty POLYGON Starter, pacote gratuito)
	var mi := MeshInstance3D.new()
	mi.mesh = _bean_mesh(bean_counter)
	var bean_mat := StandardMaterial3D.new()
	var tex_img := Image.new()
	tex_img.load_png_from_buffer(Marshalls.base64_to_raw(FileAccess.get_file_as_string("res://assets/synty-tex-%d.b64" % (bean_counter % 4 + 1)).strip_edges()))
	bean_mat.albedo_texture = ImageTexture.create_from_image(tex_img)
	bean_mat.roughness = 0.85
	mi.material_override = bean_mat
	bean_counter += 1
	person.add_child(mi)
	# Malinha de viagem colorida na mão
	_box(person, Vector3(0.55, 0.38, 0), Vector3(0.34, 0.72, 0.24), _mat(color, 0.7))
	person.scale = Vector3.ONE * 1.25
	add_child(person)
	return person


func _start_passenger_mission() -> void:
	if passenger_state != 0:
		_show_message("🧑‍🤝‍🧑 Você já tem passageiros a bordo!")
		return
	# Destino: Caruaru se estiver no Recife, senão Recife
	var dest_name := "Caruaru"
	passenger_dest = Vector3(-6400, 36, 400)
	if plane.global_position.distance_to(Vector3(-6400, 36, 400)) < 1200.0:
		dest_name = "Recife"
		passenger_dest = Vector3(-380, 8.6, 980)
	_set_gps_destination(dest_name)
	passenger_state = 1
	passenger_people.clear()
	var colors := [Color(0.9, 0.3, 0.3), Color(0.2, 0.5, 0.9), Color(0.2, 0.8, 0.4),
		Color(0.95, 0.8, 0.2), Color(0.7, 0.3, 0.9), Color(0.95, 0.55, 0.1)]
	for i in range(6):
		var start := plane.global_position + Vector3(26.0 + i * 3.0, -plane.global_position.y + 8.8, -14.0 + i * 4.0)
		if plane.global_position.y > 60.0:
			start.y = 8.8
		passenger_people.append(_spawn_passenger(start, colors[i]))
	_show_message("🧑‍🤝‍🧑 Passageiros embarcando… destino: " + dest_name + "! Aguarde todos entrarem.")


func _update_passengers(delta: float) -> void:
	if passenger_state == 1:
		var done := true
		for i in range(passenger_people.size()):
			var person: Node3D = passenger_people[i]
			var target := plane.global_position + Vector3(4.0, -2.0, 2.0 + i * 0.8)
			var dir := target - person.position
			if dir.length() > 0.5:
				person.rotation.y = atan2(dir.x, dir.z)
			person.position = person.position.move_toward(target, delta * 7.0)
			person.position.y += absf(sin(Time.get_ticks_msec() * 0.012 + i * 1.7)) * 0.06
			person.position.y = lerpf(person.position.y, plane.global_position.y - 2.0, delta * 2.0)
			if person.position.distance_to(target) > 1.2:
				done = false
			else:
				person.visible = false
		if done:
			passenger_state = 2
			_show_message("✅ Todos a bordo! Decole e leve os passageiros ao destino. Cuidado com a turbulência!")
	elif passenger_state == 2:
		# Turbulência com passageiros
		turbulence_t -= delta
		if not on_ground and plane.global_position.y > 120.0 and turbulence_t <= 0.0:
			turbulence_t = randf_range(9.0, 20.0)
			roll_angle += randf_range(-0.22, 0.22)
			pitch_angle += randf_range(-0.10, 0.10)
			_show_message("🌪 Turbulência! Passageiros segurando firme…")
		if on_ground and Vector2(plane.global_position.x - passenger_dest.x,
				plane.global_position.z - passenger_dest.z).length() < 700.0 and speed < 12.0:
			passenger_state = 3
			for i in range(passenger_people.size()):
				var person: Node3D = passenger_people[i]
				person.position = plane.global_position + Vector3(4.0, -2.0, i * 1.5)
				person.visible = true
			_show_message("🛬 Chegamos! Passageiros desembarcando…")
	elif passenger_state == 3:
		var done := true
		for i in range(passenger_people.size()):
			var person: Node3D = passenger_people[i]
			var target := person.position + Vector3(30.0, 0, 0)
			person.position.x += delta * 6.0
			if person.position.distance_to(plane.global_position) < 34.0:
				done = false
		if done:
			for person in passenger_people:
				person.queue_free()
			passenger_people.clear()
			passenger_state = 0
			score += 300
			_show_message("🎉 Transporte concluído! ★ +300 — passageiros felizes!")

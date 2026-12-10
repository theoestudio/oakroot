class_name CutoutRig
extends Node2D
## Shared 9-bone 2D cutout rig for Oakroot's woodland cast.
## Loads articulated Sprite2D rigs from res://data/rigs/<id>.json when present,
## or builds a matching storybook greybox rig using Shapes primitives.

const BONES: Array[String] = [
	"root",
	"torso",
	"head",
	"tail",
	"arm_back",
	"arm_front",
	"foot_l",
	"foot_r",
	"prop",
]

const STATES: Array[String] = [
	"idle",
	"waddle",
	"sit_read",
	"sip_tea",
	"happy_hop",
	"sleep",
]

const WOBBLE_SHADER := preload("res://shaders/wobble.gdshader")
const OUTLINE := Color("2a1d15")

const SPECIES_STYLE := {
	"hedgehog": {
		"fur": Color("b88b5e"),
		"belly": Color("f0dfc2"),
		"coat": Color("b94e3c"),
		"trim": Color("c47a2c"),
		"back_dome": Color("5a3b28"),
		"ear": "round",
		"tail": "tuft",
		"prop": "basket",
	},
	"field_mouse": {
		"fur": Color("c99e74"),
		"belly": Color("f4e6cf"),
		"coat": Color("6f8a5b"),
		"trim": Color("f3e6cc"),
		"back_dome": Color.TRANSPARENT,
		"ear": "big_round",
		"tail": "whip",
		"prop": "teacup",
	},
	"badger": {
		"fur": Color("7d7873"),
		"belly": Color("efe5d5"),
		"coat": Color("5c4230"),
		"trim": Color("e6a84c"),
		"back_dome": Color("362d28"),
		"ear": "badger",
		"tail": "brush",
		"prop": "book",
	},
	"squirrel": {
		"fur": Color("c96532"),
		"belly": Color("f2dfc0"),
		"coat": Color("d48c3b"),
		"trim": Color("5c3566"),
		"back_dome": Color.TRANSPARENT,
		"ear": "tufted",
		"tail": "plume",
		"prop": "jam_jar",
	},
	"dormouse": {
		"fur": Color("d6a468"),
		"belly": Color("f5e9d4"),
		"coat": Color("b94e3c"),
		"trim": Color("e6a84c"),
		"back_dome": Color.TRANSPARENT,
		"ear": "round",
		"tail": "tassel",
		"prop": "mug",
	},
	"little_owl": {
		"fur": Color("8b6b4c"),
		"belly": Color("efe2c8"),
		"coat": Color("4e7346"),
		"trim": Color("c47a2c"),
		"back_dome": Color("6a4f38"),
		"ear": "owl",
		"tail": "fan",
		"prop": "lantern",
	},
}

var rig_id := ""
var is_greybox := false
var skeleton: Skeleton2D
var bones: Dictionary = {}       # name -> Bone2D
var rest_pos: Dictionary = {}    # name -> Vector2
var rest_rot: Dictionary = {}    # name -> float
var parts: Dictionary = {}       # part_name -> CanvasItem
var groups: Dictionary = {}      # group_name -> Array[String]
var wobble_mats: Array[ShaderMaterial] = []

var facing := 1
var default_prop := "none"

var _part_group: Dictionary = {}
var _active_group: Dictionary = {}
var _hop_lift := 0.0
var _is_seated := false
var _phase := 0.0
var _shadow_rx := 20.0
var _shadow_ry := 6.0
var _shadow: _PartDraw
var _prev_state := ""
var _last_t := -1.0
var _state_enter_t := 0.0
var _blend_t := 1.0
var _prev_bone_pos: Dictionary = {}
var _prev_bone_rot: Dictionary = {}
var _prop_swap_t := 1.0
var _last_prop_part := ""


class _PartDraw extends Node2D:
	var fn: Callable

	func _draw() -> void:
		if fn.is_valid():
			fn.call(self)


static func create(id: String) -> CutoutRig:
	var path := "res://data/rigs/%s.json" % id
	if FileAccess.file_exists(path):
		var raw := FileAccess.get_file_as_string(path)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			var rig := CutoutRig.new()
			rig._build_from_spec(id, parsed)
			return rig
	return create_greybox(id)


static func create_greybox(id: String) -> CutoutRig:
	var rig := CutoutRig.new()
	rig._build_greybox(id)
	return rig


func _init_common(id: String) -> void:
	rig_id = id
	_phase = float(abs(id.hash()) % 628) * 0.01
	var theme: Dictionary = SPECIES_STYLE.get(id, SPECIES_STYLE["hedgehog"])
	default_prop = str(theme.get("prop", "none"))

	_shadow = _PartDraw.new()
	_shadow.name = "ContactShadow"
	_shadow.z_index = -2
	_shadow.fn = _draw_contact_shadow
	add_child(_shadow)

	skeleton = Skeleton2D.new()
	skeleton.name = "Skeleton"
	add_child(skeleton)


func _add_bone(bname: String, parent_name: String, pos: Vector2, length := 22.0, rot_deg := 0.0) -> Bone2D:
	var bone := Bone2D.new()
	bone.name = bname
	bone.set_autocalculate_length_and_angle(false)
	bone.set_length(length)
	var r := deg_to_rad(rot_deg)
	bone.position = pos
	bone.rotation = r
	bone.rest = Transform2D(r, pos)
	var parent_node: Node = bones[parent_name] if parent_name != "" and bones.has(parent_name) else skeleton
	parent_node.add_child(bone)
	bones[bname] = bone
	rest_pos[bname] = pos
	rest_rot[bname] = r
	return bone


func _build_from_spec(id: String, spec: Dictionary) -> void:
	is_greybox = false
	_init_common(id)
	if spec.has("default_prop"):
		default_prop = str(spec.get("default_prop", "none"))
	_shadow_rx = float(spec.get("shadow_rx", 22.0))
	_shadow_ry = float(spec.get("shadow_ry", 6.5))
	var base_scale := float(spec.get("base_scale", 0.5))
	for b: Dictionary in spec.get("bones", []):
		var bname := str(b.get("name", ""))
		if bname == "":
			continue
		var p_arr: Array = b.get("pos", [0.0, 0.0])
		var pos := Vector2(float(p_arr[0]), float(p_arr[1]))
		_add_bone(bname, str(b.get("parent", "")), pos, float(b.get("length", 22.0)), float(b.get("rot", 0.0)))

	# Ensure all 9 canonical bones exist even if a partial JSON omits an optional limb.
	var defaults := _default_bone_layout()
	for bname in BONES:
		if not bones.has(bname):
			var cfg: Dictionary = defaults[bname]
			_add_bone(bname, str(cfg.parent), cfg.pos, float(cfg.length), 0.0)

	var part_dir := "res://art/characters/%s/" % id
	for p: Dictionary in spec.get("parts", []):
		var pname := str(p.get("name", ""))
		if pname == "":
			continue
		var target: Node = bones.get(str(p.get("bone", "torso")), skeleton)
		var raw_tex := str(p.get("tex", ""))
		if raw_tex == "":
			var holder := Node2D.new()
			holder.name = pname
			target.add_child(holder)
			parts[pname] = holder
			continue
		var sp := Sprite2D.new()
		sp.name = pname
		var tex_path := raw_tex if raw_tex.begins_with("res://") else part_dir + raw_tex
		if ResourceLoader.exists(tex_path):
			sp.texture = load(tex_path)
		sp.centered = true
		var off: Array = p.get("offset", [0.0, 0.0])
		sp.position = Vector2(float(off[0]), float(off[1]))
		var ps := base_scale * float(p.get("scale", 1.0))
		sp.scale = Vector2(ps, ps)
		sp.rotation = deg_to_rad(float(p.get("rot", 0.0)))
		sp.z_index = int(p.get("z", 0))
		if p.has("tint"):
			sp.modulate = Color(str(p.tint))
		sp.modulate.a = float(p.get("alpha", 1.0))
		if bool(p.get("flip_h", false)):
			sp.flip_h = true
		if bool(p.get("wobble", false)):
			var mat := ShaderMaterial.new()
			mat.shader = WOBBLE_SHADER
			mat.set_shader_parameter("anchor_y", float(p.get("anchor_y", 0.88)))
			mat.set_shader_parameter("wobble_amp", float(p.get("wobble_amp", 0.016)))
			mat.set_shader_parameter("wobble_speed", float(p.get("wobble_speed", 3.0)))
			sp.material = mat
			wobble_mats.append(mat)
		target.add_child(sp)
		parts[pname] = sp

	var gspec: Dictionary = spec.get("groups", {})
	for gname in gspec.keys():
		var gstr := str(gname)
		var arr: Array[String] = []
		for item in gspec[gname]:
			var pstr := str(item)
			arr.append(pstr)
			_part_group[pstr] = gstr
		groups[gstr] = arr
		if not arr.is_empty():
			show_only(gstr, arr[0])


func _default_bone_layout() -> Dictionary:
	return {
		"root": {"parent": "", "pos": Vector2.ZERO, "length": 16.0},
		"torso": {"parent": "root", "pos": Vector2(0.0, -24.0), "length": 28.0},
		"tail": {"parent": "torso", "pos": Vector2(-13.0, 9.0), "length": 20.0},
		"head": {"parent": "torso", "pos": Vector2(2.0, -26.0), "length": 24.0},
		"arm_back": {"parent": "torso", "pos": Vector2(8.0, -13.0), "length": 16.0},
		"arm_front": {"parent": "torso", "pos": Vector2(-7.0, -11.0), "length": 16.0},
		"prop": {"parent": "arm_front", "pos": Vector2(12.0, 11.0), "length": 12.0},
		"foot_l": {"parent": "root", "pos": Vector2(-7.0, -3.0), "length": 10.0},
		"foot_r": {"parent": "root", "pos": Vector2(8.0, -3.0), "length": 10.0},
	}


func _build_greybox(id: String) -> void:
	is_greybox = true
	_init_common(id)

	var layout := _default_bone_layout()
	for bname in ["root", "torso", "tail", "head", "arm_back", "arm_front", "prop", "foot_l", "foot_r"]:
		var cfg: Dictionary = layout[bname]
		_add_bone(bname, str(cfg.parent), cfg.pos, float(cfg.length), 0.0)

	var theme: Dictionary = SPECIES_STYLE.get(id, SPECIES_STYLE["hedgehog"])
	_add_draw_part("tail", "tail", -3, _draw_tail.bind(theme))
	_add_draw_part("arm_back", "arm_back", -2, _draw_arm.bind(theme, true))
	_add_draw_part("foot_l", "foot_l", -1, _draw_foot.bind(theme))
	_add_draw_part("foot_r", "foot_r", 0, _draw_foot.bind(theme))
	_add_draw_part("torso", "torso", 1, _draw_torso.bind(theme))
	_add_draw_part("head", "head", 2, _draw_head.bind(theme))

	var face_names: Array[String] = ["face_neutral", "face_blink", "face_happy", "face_sip"]
	groups["face"] = face_names
	for fmode in ["neutral", "blink", "happy", "sip"]:
		var pname := "face_%s" % fmode
		_part_group[pname] = "face"
		_add_draw_part(pname, "head", 3, _draw_face.bind(theme, fmode))

	_add_draw_part("arm_front", "arm_front", 4, _draw_arm.bind(theme, false))

	var prop_names: Array[String] = [
		"prop_none",
		"prop_basket",
		"prop_teacup",
		"prop_book",
		"prop_jam_jar",
		"prop_mug",
		"prop_lantern",
	]
	groups["prop"] = prop_names
	for pkey in ["none", "basket", "teacup", "book", "jam_jar", "mug", "lantern"]:
		var pname := "prop_%s" % pkey
		_part_group[pname] = "prop"
		_add_draw_part(pname, "prop", 5, _draw_prop.bind(pkey))

	show_only("face", "face_neutral")
	show_only("prop", "prop_%s" % default_prop if parts.has("prop_%s" % default_prop) else "prop_none")


func _add_draw_part(pname: String, bone_name: String, z: int, draw_fn: Callable) -> _PartDraw:
	var node := _PartDraw.new()
	node.name = pname
	node.z_index = z
	node.fn = draw_fn
	var target: Node = bones.get(bone_name, skeleton)
	target.add_child(node)
	parts[pname] = node
	return node


func show_only(group_name: String, active_part: String) -> void:
	_active_group[group_name] = active_part
	for pname: String in groups.get(group_name, []):
		if parts.has(pname):
			(parts[pname] as CanvasItem).visible = (pname == active_part)


func set_group(group_name: String, active_part: String) -> void:
	show_only(group_name, active_part)


func active_in_group(group_name: String) -> String:
	return str(_active_group.get(group_name, ""))


func set_facing(dir: int) -> void:
	facing = -1 if dir < 0 else 1
	if skeleton:
		skeleton.scale.x = float(facing)


func step_anim(state: String, t: float, blink := false, prop_override := "") -> void:
	if not skeleton:
		return
	var dt := (t - _last_t) if (_last_t >= 0.0 and t >= _last_t) else -1.0
	if _prev_state != "" and state != _prev_state and dt >= 0.0 and dt <= 0.25:
		for bname: String in bones:
			var prev_b: Bone2D = bones[bname]
			_prev_bone_pos[bname] = prev_b.position
			_prev_bone_rot[bname] = prev_b.rotation
		_blend_t = 0.0
		_state_enter_t = t
	elif _prev_state == "" or dt < 0.0 or dt > 0.25:
		_state_enter_t = 0.0
		_blend_t = 1.0
		_prop_swap_t = 1.0
		_prev_bone_pos.clear()
		_prev_bone_rot.clear()

	if dt > 0.0 and dt <= 0.25:
		_blend_t = minf(1.0, _blend_t + dt / 0.16)
		_prop_swap_t = minf(1.0, _prop_swap_t + dt / 0.18)
	_prev_state = state
	_last_t = t

	for bname: String in bones:
		var bone: Bone2D = bones[bname]
		bone.position = rest_pos[bname]
		bone.rotation = rest_rot[bname]
		bone.scale = Vector2.ONE

	var squash := 0.0
	var lean := 0.0
	var jiggle := 0.0
	var amp := 0.016
	var sip_lift := 0.0
	_hop_lift = 0.0
	_is_seated = (state == "sit_read")

	var is_owl := (rig_id == "little_owl")
	var p_t := t + _phase
	match state:
		"waddle":
			var w := p_t * 7.2
			var stride := sin(w)
			var swing_vel := cos(w)
			var step_bob := absf(swing_vel)
			_hop_lift = step_bob * 2.2
			_pose_bone("root", Vector2(0.0, -_hop_lift), 0.0)
			_pose_bone("torso", Vector2(0.0, step_bob * 0.8), stride * 3.5, Vector2(1.0 + step_bob * 0.02, 1.0 - step_bob * 0.02))
			_pose_bone("head", Vector2(1.0, step_bob * 0.5), -stride * 2.5 + 1.5)
			_pose_bone("tail", Vector2.ZERO, sin(w - 0.8) * 12.0)
			if is_owl:
				_pose_bone("arm_back", Vector2.ZERO, -5.0 - step_bob * 5.0 + stride * 4.0)
				_pose_bone("arm_front", Vector2.ZERO, 5.0 + step_bob * 5.0 + stride * 4.0)
				_pose_bone("prop", Vector2(0.0, step_bob * 0.6), -stride * 7.0)
			else:
				_pose_bone("arm_back", Vector2.ZERO, stride * 18.0)
				_pose_bone("arm_front", Vector2.ZERO, -stride * 16.0)
			# Pendulum leg swing: negative angle swings hanging foot forward (+X); lift during forward swing.
			var foot_l_y := -swing_vel * 3.0 if swing_vel > 0.0 else step_bob * 1.4
			var foot_r_y := swing_vel * 3.0 if swing_vel < 0.0 else step_bob * 1.4
			_pose_bone("foot_l", Vector2(stride * 1.2, foot_l_y), -stride * 16.0)
			_pose_bone("foot_r", Vector2(-stride * 1.2, foot_r_y), stride * 16.0)
			squash = -step_bob * 0.03
			lean = 0.04
		"sit_read":
			var sway := sin(p_t * 2.1)
			_pose_bone("root", Vector2(0.0, 3.0), 0.0)
			_pose_bone("torso", Vector2(-1.0, 2.0 + sway * 0.6), -4.0 + sway * 1.4, Vector2(1.03, 0.96))
			_pose_bone("head", Vector2(1.5, 1.8 + sway * 0.5), 9.0 + sin(p_t * 1.3) * 2.5)
			_pose_bone("tail", Vector2.ZERO, 8.0 + sway * 6.0)
			if is_owl:
				_pose_bone("arm_back", Vector2(-0.5, 1.0), -6.0 - sway * 1.5)
				_pose_bone("arm_front", Vector2(0.5, 1.0), 2.0 + sway * 1.5)
				_pose_bone("prop", Vector2(-1.0, 2.0), 6.0)
			else:
				_pose_bone("arm_back", Vector2(1.5, 1.5), -10.0)
				_pose_bone("arm_front", Vector2(2.0, 2.5), -11.0 + sway * 2.0)
				_pose_bone("prop", Vector2(0.0, 1.0), 6.0)
			_pose_bone("foot_l", Vector2(3.5, -3.5), -22.0)
			_pose_bone("foot_r", Vector2(5.0, -3.0), -18.0)
			squash = 0.03
			lean = 0.03
		"sip_tea":
			var sip_t := maxf(0.0, t - _state_enter_t)
			sip_lift = 0.5 - 0.5 * cos(sip_t * 2.4)
			_pose_bone("root", Vector2(0.0, 1.0), 0.0)
			_pose_bone("torso", Vector2(0.0, sip_lift * 1.0), -2.0 * sip_lift, Vector2(1.02, 0.98))
			_pose_bone("head", Vector2(1.0, sip_lift * 1.2), 6.0 * sip_lift)
			_pose_bone("tail", Vector2.ZERO, sin(p_t * 2.6) * 7.0)
			if is_owl:
				_pose_bone("arm_back", Vector2(1.0 * sip_lift, -1.5 * sip_lift), -4.0 - 20.0 * sip_lift)
				_pose_bone("arm_front", Vector2.ZERO, 2.0 + 3.0 * sip_lift)
				_pose_bone("prop", Vector2(2.5 * sip_lift, -17.5 * sip_lift), -6.0 * sip_lift)
			else:
				if bones.has("arm_back"):
					var ab: Bone2D = bones["arm_back"]
					ab.position = rest_pos["arm_back"]
					ab.rotation = deg_to_rad(6.0)
				if bones.has("arm_front"):
					var af: Bone2D = bones["arm_front"]
					var af_rest_deg := rad_to_deg(float(rest_rot.get("arm_front", 0.0)))
					var lift_span := 24.0 if af_rest_deg < -10.0 else 32.0
					var base_deg := minf(af_rest_deg - 4.0, -6.0)
					af.position = (rest_pos["arm_front"] as Vector2) + Vector2(2.0 * sip_lift, -3.5 * sip_lift)
					af.rotation = deg_to_rad(base_deg - lift_span * sip_lift)
				_pose_bone("prop", Vector2.ZERO, 16.0 * sip_lift)
			_pose_bone("foot_l", Vector2.ZERO, 0.0)
			_pose_bone("foot_r", Vector2(1.0, 0.0), 0.0)
			squash = 0.02 * sip_lift
		"happy_hop":
			var arc := absf(sin(p_t * 6.5))
			var bounce := sin(p_t * 6.5)
			_hop_lift = arc * 15.0
			_pose_bone("root", Vector2(0.0, -_hop_lift), 0.0)
			_pose_bone("torso", Vector2(0.0, (1.0 - arc) * 2.5), bounce * 4.0, Vector2(0.96 + (1.0 - arc) * 0.08, 1.05 - (1.0 - arc) * 0.08))
			_pose_bone("head", Vector2(0.0, -arc * 1.6), -bounce * 5.0)
			_pose_bone("tail", Vector2.ZERO, sin(p_t * 11.0) * 16.0)
			if is_owl:
				_pose_bone("arm_back", Vector2(1.0 * arc, -1.0 * arc), -16.0 - arc * 28.0)
				_pose_bone("arm_front", Vector2(-1.0 * arc, -1.0 * arc), 14.0 + arc * 26.0)
				_pose_bone("prop", Vector2(1.0, -arc * 1.5), bounce * 8.0)
			else:
				_pose_bone("arm_back", Vector2(1.5, -3.0), -105.0 + arc * 16.0)
				_pose_bone("arm_front", Vector2(1.5, 1.0), -22.0 + arc * 10.0)
				_pose_bone("prop", Vector2(2.0, 2.0), bounce * 7.0)
			_pose_bone("foot_l", Vector2(0.8, -arc * 2.5), -10.0 * arc)
			_pose_bone("foot_r", Vector2(-0.8, -arc * 2.5), 10.0 * arc)
			squash = (1.0 - arc) * 0.08 - arc * 0.07
			jiggle = 0.22
		"sleep":
			var breath := sin(p_t * 1.6)
			_pose_bone("root", Vector2(0.0, 4.0), 0.0)
			_pose_bone("torso", Vector2(0.0, 1.5 + breath * 1.2), 5.0, Vector2(1.04 + breath * 0.02, 0.94 - breath * 0.02))
			_pose_bone("head", Vector2(2.0, 3.0 + breath * 0.9), 13.0 + breath * 1.8)
			_pose_bone("tail", Vector2(-1.5, 2.0), 18.0 + breath * 3.5)
			if is_owl:
				_pose_bone("arm_back", Vector2(-1.5, 1.0), 4.0 - breath * 1.2)
				_pose_bone("arm_front", Vector2(0.8, 1.0), -3.0 + breath * 1.2)
			else:
				_pose_bone("arm_back", Vector2(-1.0, 1.5), 11.0)
				_pose_bone("arm_front", Vector2(1.5, 1.5), 14.0)
			_pose_bone("foot_l", Vector2(1.5, 1.5), -2.0)
			_pose_bone("foot_r", Vector2(2.5, 1.0), -2.0)
			squash = 0.04 + breath * 0.02
			amp = 0.010
		_:
			var breath := sin(p_t * 2.6)
			_pose_bone("root", Vector2.ZERO, 0.0)
			_pose_bone("torso", Vector2(0.0, breath * 1.1), breath * 1.4, Vector2(1.0 + breath * 0.02, 1.0 - breath * 0.02))
			_pose_bone("head", Vector2(0.0, breath * 0.7), sin(p_t * 1.7) * 2.6)
			_pose_bone("tail", Vector2.ZERO, sin(p_t * 3.1) * 9.0)
			if is_owl:
				_pose_bone("arm_back", Vector2.ZERO, -2.0 - breath * 2.5)
				_pose_bone("arm_front", Vector2.ZERO, 2.0 + breath * 2.5)
				_pose_bone("prop", Vector2(0.0, breath * 0.5), breath * 2.5)
			else:
				_pose_bone("arm_back", Vector2.ZERO, 6.0 + breath * 3.0)
				_pose_bone("arm_front", Vector2.ZERO, -4.0 - breath * 3.0)
			_pose_bone("foot_l", Vector2.ZERO, 0.0)
			_pose_bone("foot_r", Vector2.ZERO, 0.0)
			squash = breath * 0.025

	if _blend_t < 1.0 and not _prev_bone_pos.is_empty():
		var bk := smoothstep(0.0, 1.0, _blend_t)
		for bname: String in bones:
			if _prev_bone_pos.has(bname):
				var bone: Bone2D = bones[bname]
				bone.position = (_prev_bone_pos[bname] as Vector2).lerp(bone.position, bk)
				bone.rotation = lerp_angle(float(_prev_bone_rot[bname]), bone.rotation, bk)

	for mat: ShaderMaterial in wobble_mats:
		mat.set_shader_parameter("anim_time", t)
		mat.set_shader_parameter("squash", squash)
		mat.set_shader_parameter("lean", lean)
		mat.set_shader_parameter("jiggle", jiggle)
		mat.set_shader_parameter("phase", _phase)
		mat.set_shader_parameter("wobble_amp", amp)

	_update_groups(state, t, blink, prop_override, sip_lift, dt)
	if _shadow:
		_shadow.queue_redraw()


func _update_groups(state: String, _t: float, blink: bool, prop_override: String, sip_lift := 0.0, dt := -1.0) -> void:
	if groups.has("face"):
		var fpart := "face_neutral"
		if state == "sleep" or blink:
			fpart = "face_blink"
		elif state == "happy_hop":
			fpart = "face_happy"
		elif state == "sip_tea":
			fpart = "face_sip" if sip_lift > 0.55 else "face_happy"
		if parts.has(fpart):
			show_only("face", fpart)

	if groups.has("prop"):
		var target_prop := prop_override if prop_override != "" else default_prop
		if state == "sip_tea":
			target_prop = "mug" if default_prop == "mug" else "teacup"
		elif state == "sit_read":
			target_prop = "book"
		elif state == "sleep":
			target_prop = "none"
		var pp := "prop_%s" % target_prop
		if not parts.has(pp):
			pp = "prop_none"
		if _last_prop_part != "" and pp != _last_prop_part:
			if dt >= 0.0 and dt <= 0.25:
				_prop_swap_t = minf(1.0, dt / 0.18)
			else:
				_prop_swap_t = 1.0
		_last_prop_part = pp
		show_only("prop", pp)
		if bones.has("prop") and _prop_swap_t < 1.0:
			var psc := smoothstep(0.0, 1.0, _prop_swap_t)
			(bones["prop"] as Bone2D).scale = Vector2(psc, psc)


func _pose_bone(bname: String, dpos: Vector2, drot_deg := 0.0, scl := Vector2.ONE) -> void:
	if not bones.has(bname):
		return
	var bone: Bone2D = bones[bname]
	bone.position = (rest_pos[bname] as Vector2) + dpos
	bone.rotation = float(rest_rot[bname]) + deg_to_rad(drot_deg)
	bone.scale = scl


func _draw_contact_shadow(ci: CanvasItem) -> void:
	if _is_seated:
		return
	var k := clampf(1.0 - _hop_lift / 26.0, 0.45, 1.0)
	Shapes.ellipse(ci, Vector2(0.0, 1.5), _shadow_rx * k, _shadow_ry * k, Color(0.11, 0.07, 0.04, 0.36 * k))


func _draw_tail(ci: CanvasItem, theme: Dictionary) -> void:
	var fur: Color = theme.fur
	var coat: Color = theme.coat
	match str(theme.tail):
		"plume":
			_oellipse(ci, Vector2(-10.0, -14.0), 11.0, 18.0, fur)
			Shapes.ellipse(ci, Vector2(-11.0, -16.0), 6.0, 10.0, theme.belly)
		"whip":
			var pts := PackedVector2Array([
				Vector2.ZERO,
				Vector2(-6, 3.5),
				Vector2(-12, 4.0),
				Vector2(-17, 0.5),
				Vector2(-19, -5.0),
				Vector2(-17, -10.5),
				Vector2(-13, -13.0),
			])
			Shapes.polyline(ci, pts, OUTLINE, 4.5)
			Shapes.polyline(ci, pts, fur.lightened(0.15), 2.2)
		"brush":
			_oellipse(ci, Vector2(-8.0, 2.0), 10.0, 5.5, fur.darkened(0.2))
			Shapes.ellipse(ci, Vector2(-14.0, 2.0), 4.0, 3.0, theme.belly)
		"tassel":
			Shapes.polyline(ci, PackedVector2Array([Vector2.ZERO, Vector2(-12, 2), Vector2(-16, -6)]), OUTLINE, 4.0)
			Shapes.polyline(ci, PackedVector2Array([Vector2.ZERO, Vector2(-12, 2), Vector2(-16, -6)]), fur, 2.0)
			_odisc(ci, Vector2(-17.0, -7.0), 4.5, fur.darkened(0.15))
		"fan":
			_oellipse(ci, Vector2(-7.0, 3.0), 9.0, 5.0, coat.darkened(0.15))
		_:
			_odisc(ci, Vector2(-4.0, 0.0), 5.0, fur.darkened(0.15))


func _draw_foot(ci: CanvasItem, theme: Dictionary) -> void:
	var col: Color = (theme.fur as Color).darkened(0.18)
	_oellipse(ci, Vector2(2.0, 1.5), 6.5, 4.0, col)


func _draw_arm(ci: CanvasItem, theme: Dictionary, is_back: bool) -> void:
	var sleeve: Color = (theme.coat as Color).darkened(0.16 if is_back else 0.0)
	var paw: Color = (theme.fur as Color).darkened(0.12 if is_back else 0.0)
	if str(theme.ear) == "owl":
		_oellipse(ci, Vector2(2.0, 7.0), 6.5, 13.0, sleeve)
	else:
		_oellipse(ci, Vector2(2.0, 6.0), 4.5, 9.5, sleeve)
		_odisc(ci, Vector2(3.0, 14.0), 4.0, paw)


func _draw_torso(ci: CanvasItem, theme: Dictionary) -> void:
	var fur: Color = theme.fur
	var belly: Color = theme.belly
	var coat: Color = theme.coat
	var trim: Color = theme.trim
	var dome: Color = theme.back_dome

	if dome.a > 0.05:
		_oellipse(ci, Vector2(-5.0, -3.0), 17.0, 18.0, dome)
		if str(theme.ear) == "round":
			for off in [Vector2(-15.0, -14.0), Vector2(-18.0, -5.0), Vector2(-15.0, 5.0)]:
				_odisc(ci, off, 4.2, dome.darkened(0.15))

	_oellipse(ci, Vector2(0.0, 0.0), 14.5, 16.5, coat)
	Shapes.ellipse(ci, Vector2(4.0, 1.0), 8.5, 12.5, belly if str(theme.coat) != str(belly) else coat.lightened(0.2))

	if str(theme.ear) == "owl":
		for pt in [Vector2(1.0, -3.0), Vector2(6.0, -1.0), Vector2(3.0, 5.0)]:
			Shapes.ellipse(ci, pt, 2.2, 1.4, fur.darkened(0.1))
	else:
		# Collar / waistcoat hem
		Shapes.rrect(ci, Rect2(-10.0, -15.5, 20.0, 4.5), trim, 2.2)
		Shapes.disc(ci, Vector2(6.0, -4.0), 2.0, trim)
		Shapes.disc(ci, Vector2(6.0, 3.0), 2.0, trim)


func _draw_head(ci: CanvasItem, theme: Dictionary) -> void:
	var fur: Color = theme.fur
	var belly: Color = theme.belly
	var estyle := str(theme.ear)

	# Ears / feather tufts behind head silhouette
	match estyle:
		"big_round":
			_odisc(ci, Vector2(-7.0, -13.0), 8.5, fur)
			Shapes.disc(ci, Vector2(-6.5, -13.0), 5.0, Color("e6b8a2"))
			_odisc(ci, Vector2(8.0, -14.0), 8.5, fur)
			Shapes.disc(ci, Vector2(8.5, -14.0), 5.0, Color("e6b8a2"))
		"tufted":
			_oellipse(ci, Vector2(-6.0, -14.0), 4.0, 8.0, fur)
			_oellipse(ci, Vector2(7.0, -15.0), 4.0, 8.0, fur)
		"badger":
			_odisc(ci, Vector2(-8.0, -11.0), 5.2, fur.darkened(0.25))
			_odisc(ci, Vector2(7.0, -12.0), 5.2, fur.darkened(0.25))
		"owl":
			Shapes.poly(ci, PackedVector2Array([Vector2(-12, -10), Vector2(-8, -20), Vector2(-2, -12)]), OUTLINE)
			Shapes.poly(ci, PackedVector2Array([Vector2(-10, -11), Vector2(-8, -18), Vector2(-3, -12)]), fur)
			Shapes.poly(ci, PackedVector2Array([Vector2(3, -12), Vector2(10, -20), Vector2(13, -10)]), OUTLINE)
			Shapes.poly(ci, PackedVector2Array([Vector2(4, -12), Vector2(9, -18), Vector2(11, -11)]), fur)
		_:
			_odisc(ci, Vector2(-8.0, -11.0), 5.5, fur)
			Shapes.disc(ci, Vector2(-7.5, -11.0), 3.0, Color("e6b8a2"))
			_odisc(ci, Vector2(6.0, -12.0), 5.5, fur)
			Shapes.disc(ci, Vector2(6.5, -12.0), 3.0, Color("e6b8a2"))

	# Head base
	_oellipse(ci, Vector2(1.0, -1.0), 14.5, 13.0, fur)

	if estyle == "badger":
		Shapes.ellipse(ci, Vector2(3.5, -1.0), 9.5, 11.5, belly)
		Shapes.rrect(ci, Rect2(-2.0, -11.0, 4.8, 17.0), Color("2f2926"), 2.0)
		Shapes.rrect(ci, Rect2(6.5, -10.0, 4.4, 15.0), Color("2f2926"), 2.0)
	elif estyle == "owl":
		Shapes.disc(ci, Vector2(-2.0, -2.0), 6.2, belly)
		Shapes.disc(ci, Vector2(8.0, -2.0), 6.2, belly)
	else:
		Shapes.ellipse(ci, Vector2(6.0, 2.0), 9.5, 8.0, belly)
		# Snout bump for hedgehog/mouse/squirrel
		if estyle != "badger":
			_oellipse(ci, Vector2(12.5, 1.5), 5.5, 4.2, belly.lightened(0.05))


func _draw_face(ci: CanvasItem, theme: Dictionary, mode: String) -> void:
	var is_owl := str(theme.ear) == "owl"
	var eye_l := Vector2(-1.5, -2.5) if is_owl else Vector2(1.5, -2.5)
	var eye_r := Vector2(8.0, -2.5) if is_owl else Vector2(10.0, -2.5)

	match mode:
		"blink":
			Shapes.polyline(ci, PackedVector2Array([eye_l + Vector2(-2.5, 0), eye_l + Vector2(2.5, 0.5)]), OUTLINE, 2.0)
			Shapes.polyline(ci, PackedVector2Array([eye_r + Vector2(-2.5, 0), eye_r + Vector2(2.5, 0.5)]), OUTLINE, 2.0)
		"happy":
			Shapes.arc(ci, eye_l + Vector2(0, 1), 2.8, PI * 1.1, PI * 1.9, 6, OUTLINE, 2.1)
			Shapes.arc(ci, eye_r + Vector2(0, 1), 2.8, PI * 1.1, PI * 1.9, 6, OUTLINE, 2.1)
			Shapes.ellipse(ci, Vector2(-2.5, 3.0), 3.0, 1.8, Color(0.85, 0.45, 0.40, 0.5))
		"sip":
			Shapes.arc(ci, eye_l + Vector2(0, 1), 2.6, PI * 1.1, PI * 1.9, 6, OUTLINE, 2.0)
			Shapes.arc(ci, eye_r + Vector2(0, 1), 2.6, PI * 1.1, PI * 1.9, 6, OUTLINE, 2.0)
		_:
			Shapes.disc(ci, eye_l, 2.4, OUTLINE)
			Shapes.disc(ci, eye_r, 2.4, OUTLINE)
			Shapes.disc(ci, eye_l + Vector2(-0.7, -0.8), 0.8, Color.WHITE)
			Shapes.disc(ci, eye_r + Vector2(-0.7, -0.8), 0.8, Color.WHITE)

	if str(theme.ear) == "badger":
		Shapes.ring(ci, eye_l, 4.2, 1.2, Color("d49a38"))
		Shapes.ring(ci, eye_r, 4.2, 1.2, Color("d49a38"))

	if is_owl:
		Shapes.poly(ci, PackedVector2Array([Vector2(3.5, -1.0), Vector2(6.5, 1.0), Vector2(3.8, 3.5)]), OUTLINE)
		Shapes.poly(ci, PackedVector2Array([Vector2(4.0, -0.5), Vector2(6.0, 1.0), Vector2(4.2, 2.8)]), Color("d99138"))
	else:
		Shapes.disc(ci, Vector2(15.5, 0.5), 2.3, OUTLINE)
		if mode == "happy":
			Shapes.arc(ci, Vector2(9.5, 4.0), 3.2, 0.15, PI - 0.15, 6, OUTLINE, 1.8)
		elif mode == "sip":
			Shapes.disc(ci, Vector2(10.5, 4.8), 1.4, OUTLINE)


func _draw_prop(ci: CanvasItem, prop_key: String) -> void:
	match prop_key:
		"basket":
			_oellipse(ci, Vector2(2.0, 3.0), 7.5, 5.5, Color("c47a2c"))
			Shapes.arc(ci, Vector2(2.0, 0.0), 6.0, PI, TAU, 8, OUTLINE, 2.0)
		"teacup":
			_oellipse(ci, Vector2(1.0, 1.0), 5.5, 4.5, Color("f3e6cc"))
			Shapes.ellipse(ci, Vector2(1.0, -2.5), 4.5, 1.6, Color("8a5328"))
			Shapes.ring(ci, Vector2(6.8, 1.0), 2.3, 1.4, OUTLINE)
		"book":
			Shapes.rrect(ci, Rect2(-5.0, -4.0, 13.0, 10.0), Color("b94e3c"), 2.0)
			Shapes.rrect_line(ci, Rect2(-5.0, -4.0, 13.0, 10.0), OUTLINE, 2.0, 1.8)
			Shapes.rrect(ci, Rect2(-3.0, -2.5, 9.0, 7.0), Color("f3e6cc"), 1.0)
		"jam_jar":
			Shapes.rrect(ci, Rect2(-4.0, -4.0, 9.0, 11.0), Color("9b335c"), 2.5)
			Shapes.rrect_line(ci, Rect2(-4.0, -4.0, 9.0, 11.0), OUTLINE, 2.5, 1.8)
			Shapes.rrect(ci, Rect2(-4.5, -5.5, 10.0, 3.5), Color("e6c280"), 1.5)
		"mug":
			Shapes.rrect(ci, Rect2(-4.0, -3.5, 8.5, 9.0), Color("6f8a5b"), 2.0)
			Shapes.rrect_line(ci, Rect2(-4.0, -3.5, 8.5, 9.0), OUTLINE, 2.0, 1.8)
		"lantern":
			Shapes.rrect(ci, Rect2(-4.0, -2.0, 8.5, 10.5), Color("e6a84c"), 2.0)
			Shapes.rrect_line(ci, Rect2(-4.0, -2.0, 8.5, 10.5), OUTLINE, 2.0, 1.8)
			Shapes.arc(ci, Vector2(0.2, -2.0), 3.8, PI, TAU, 6, OUTLINE, 1.6)


func _oellipse(ci: CanvasItem, center: Vector2, rx: float, ry: float, col: Color, border := 2.0) -> void:
	Shapes.ellipse(ci, center, rx + border, ry + border, OUTLINE)
	Shapes.ellipse(ci, center, rx, ry, col)


func _odisc(ci: CanvasItem, center: Vector2, r: float, col: Color, border := 2.0) -> void:
	Shapes.disc(ci, center, r + border, OUTLINE)
	Shapes.disc(ci, center, r, col)

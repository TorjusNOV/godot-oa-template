extends Node3D
class_name GP400Controller

const JOINT_COUNT: int = 6
const DEFAULT_JOINT_PATHS: Array[NodePath] = [
	NodePath("Base/Joint1"),
	NodePath("Base/Joint1/Joint2"),
	NodePath("Base/Joint1/Joint2/Joint3"),
	NodePath("Base/Joint1/Joint2/Joint3/Joint4"),
	NodePath("Base/Joint1/Joint2/Joint3/Joint4/Joint5"),
	NodePath("Base/Joint1/Joint2/Joint3/Joint4/Joint5/Joint6"),
]

@export var base_path: NodePath = NodePath("Base")
@export var tool_flange_path: NodePath = NodePath("Base/Joint1/Joint2/Joint3/Joint4/Joint5/Joint6/ToolFlange")
@export var joint_paths: Array[NodePath] = DEFAULT_JOINT_PATHS
@export var joint_axes: Array[Vector3] = [
	Vector3(0, 1, 0),
	Vector3(1, 0, 0),
	Vector3(1, 0, 0),
	Vector3(0, 0, 1),
	Vector3(1, 0, 0),
	Vector3(0, 0, 1),
]

var _base: Node3D
var _tool_flange: Node3D
var _joints: Array[Node3D] = []
var _joint_base_transforms: Array[Transform3D] = []
var _joint_angles: Array[float] = []
var _mounted_tool: Node3D
var _mounted_tool_id: String = ""
var _mounted_tool_scene_path: String = ""

func _ready() -> void:
	_resolve_nodes()

func is_ready() -> bool:
	return _base != null and _tool_flange != null and _joints.size() == JOINT_COUNT

func set_joint_angle(index: int, angle_rad: float) -> bool:
	if not _ensure_ready():
		return false
	if index < 0 or index >= JOINT_COUNT:
		return false

	var axis := _axis_for_joint(index)
	if axis.is_zero_approx():
		return false

	var joint := _joints[index]
	joint.transform = _joint_base_transforms[index]
	joint.rotate_object_local(axis.normalized(), angle_rad)
	_joint_angles[index] = angle_rad
	return true

func set_joint_angles(angles_rad: Array) -> bool:
	if angles_rad.size() != JOINT_COUNT:
		return false
	for i in range(JOINT_COUNT):
		if not set_joint_angle(i, float(angles_rad[i])):
			return false
	return true

func get_joint_angles() -> Array:
	return _joint_angles.duplicate()

func set_base_position(position: Vector3) -> bool:
	if not _ensure_ready():
		return false
	_base.position = position
	return true

func get_base_position() -> Vector3:
	if not _ensure_ready():
		return Vector3.ZERO
	return _base.position

func set_tool_from_path(tool_scene_path: String, tool_id: String = "") -> bool:
	if not _ensure_ready():
		return false

	var normalized_path := tool_scene_path.strip_edges()
	if normalized_path == "" or normalized_path.to_lower() == "none":
		return clear_tool()

	if not normalized_path.begins_with("res://"):
		push_error("Tool scene paths must use res:// paths: %s" % normalized_path)
		return false

	if not ResourceLoader.exists(normalized_path, "PackedScene"):
		push_error("Tool scene does not exist: %s" % normalized_path)
		return false

	var resource := load(normalized_path)
	if not (resource is PackedScene):
		push_error("Tool resource is not a PackedScene: %s" % normalized_path)
		return false

	return set_tool(resource as PackedScene, tool_id)

func set_tool(tool_scene: PackedScene, tool_id: String = "", tool_transform: Transform3D = Transform3D.IDENTITY) -> bool:
	if not _ensure_ready() or tool_scene == null:
		return false

	clear_tool()

	var instance := tool_scene.instantiate()
	if not (instance is Node3D):
		instance.queue_free()
		push_error("Tool scene root must be Node3D.")
		return false

	_mounted_tool = instance as Node3D
	_mounted_tool.name = _tool_node_name(tool_id)
	_mounted_tool.transform = tool_transform
	_tool_flange.add_child(_mounted_tool)
	_mounted_tool_id = tool_id.strip_edges()
	_mounted_tool_scene_path = tool_scene.resource_path
	return true

func clear_tool() -> bool:
	if not _ensure_ready():
		return false
	if _mounted_tool != null and is_instance_valid(_mounted_tool):
		_tool_flange.remove_child(_mounted_tool)
		_mounted_tool.queue_free()
	_mounted_tool = null
	_mounted_tool_id = ""
	_mounted_tool_scene_path = ""
	return true

func get_tool_state() -> Dictionary:
	var mounted := _mounted_tool != null and is_instance_valid(_mounted_tool)
	return {
		"mounted": mounted,
		"id": _mounted_tool_id if mounted else "",
		"path": _mounted_tool_scene_path if mounted else "",
	}

func _ensure_ready() -> bool:
	if not is_ready():
		_resolve_nodes()
	return is_ready()

func _resolve_nodes() -> void:
	_base = get_node_or_null(base_path) as Node3D
	_tool_flange = get_node_or_null(tool_flange_path) as Node3D
	_joints.clear()
	_joint_base_transforms.clear()
	_joint_angles.clear()

	var paths := joint_paths
	if paths.is_empty():
		paths = DEFAULT_JOINT_PATHS

	if paths.size() != JOINT_COUNT:
		push_error("GP400 requires exactly %d joint paths." % JOINT_COUNT)
		return

	for path in paths:
		var joint := get_node_or_null(path) as Node3D
		if joint == null:
			push_error("GP400 joint not found: %s" % str(path))
			_joints.clear()
			_joint_base_transforms.clear()
			_joint_angles.clear()
			return
		_joints.append(joint)
		_joint_base_transforms.append(joint.transform)
		_joint_angles.append(0.0)

	if _base == null:
		push_error("GP400 base not found: %s" % str(base_path))
	if _tool_flange == null:
		push_error("GP400 tool flange not found: %s" % str(tool_flange_path))

func _axis_for_joint(index: int) -> Vector3:
	if index < joint_axes.size():
		return joint_axes[index]
	return Vector3.ZERO

func _tool_node_name(tool_id: String) -> String:
	var stripped := tool_id.strip_edges()
	if stripped == "":
		return "MountedTool"
	return stripped.replace(" ", "_")

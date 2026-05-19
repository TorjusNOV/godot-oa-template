extends Node

## Main scene bridge dispatcher.
##
## Wires ProjectIpcBridge requests to the GP400 controller and exposes the
## robot control methods used by the WinCC OA route.

const SCHEMA_VERSION: int = 1
const JOINT_COUNT: int = 6

@onready var ipc_bridge: ProjectIpcBridge = $ProjectIPCBridge
@onready var robot: GP400Controller = $GP400
@onready var camera_controller: CameraController = $Camera3D

func _ready() -> void:
	if ipc_bridge == null:
		push_error("ProjectIPCBridge node not found at $ProjectIPCBridge")
		return

	ipc_bridge.request_received.connect(_on_request)
	ipc_bridge.bridge_connected.connect(_on_bridge_connected)

func set_camera_target(object_name: String, zoom: float = -1.0, duration: float = 0.0, curve: String = "smooth") -> bool:
	var target_node: Node = _find_node_by_name_or_path(object_name.strip_edges())
	if not (target_node is Node3D):
		return false
	return _focus_camera_target(target_node as Node3D, zoom, duration, curve)

func _on_bridge_connected() -> void:
	# Tell the EWO we are alive and ready to accept requests.
	ipc_bridge.send_event("ready", {
		"schema_version": SCHEMA_VERSION,
		"time_ms": Time.get_ticks_msec()
	})

func _on_request(method: String, params: Dictionary, correlation_id: String, _route: String) -> void:
	match method:
		"ping":
			ipc_bridge.send_response(correlation_id, {
				"ok": true,
				"time_ms": Time.get_ticks_msec()
			})
		"get_state":
			ipc_bridge.send_response(correlation_id, _get_state())
		"set_joint":
			_handle_set_joint(params, correlation_id)
		"set_joints":
			_handle_set_joints(params, correlation_id)
		"get_joints":
			if _require_robot(correlation_id):
				ipc_bridge.send_response(correlation_id, _joints_snapshot())
		"set_base_position":
			_handle_set_base_position(params, correlation_id)
		"set_tool":
			_handle_set_tool(params, correlation_id)
		"set_camera_target":
			_handle_set_camera_target(params, correlation_id)
		"focus_camera":
			_handle_set_camera_target(params, correlation_id)
		_:
			ipc_bridge.send_error(
				correlation_id,
				"method_not_found",
				"Unknown method: %s" % method,
				{ "method": method }
			)

func _get_state() -> Dictionary:
	var state: Dictionary = {
		"schema_version": SCHEMA_VERSION,
		"app_id": ipc_bridge.app_id,
		"route": ipc_bridge.route,
		"project_name": str(ProjectSettings.get_setting("application/config/name", "")),
		"time_ms": Time.get_ticks_msec()
	}
	if robot != null and robot.is_ready():
		state["joints_deg"] = _angles_deg()
		state["base_position"] = _vec3_to_dict(robot.get_base_position())
		state["tool"] = robot.get_tool_state()
	if camera_controller != null:
		state["camera"] = _camera_snapshot()
	return state

# ---- Robot method handlers ------------------------------------------------

func _handle_set_joint(params: Dictionary, correlation_id: String) -> void:
	if not _require_robot(correlation_id):
		return
	if not params.has("index") or not params.has("angle"):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"set_joint requires 'index' and 'angle'")
		return
	var index: int = int(params["index"])
	if index < 0 or index >= JOINT_COUNT:
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"index out of range (0..%d)" % (JOINT_COUNT - 1),
			{ "index": index })
		return
	var angle_deg: float = float(params["angle"])
	if not robot.set_joint_angle(index, deg_to_rad(angle_deg)):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"Failed to set joint angle")
		return
	ipc_bridge.send_response(correlation_id, _joints_snapshot())
	_emit_joints_changed()

func _handle_set_joints(params: Dictionary, correlation_id: String) -> void:
	if not _require_robot(correlation_id):
		return
	if not params.has("angles"):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"set_joints requires 'angles' (array of %d numbers)" % JOINT_COUNT)
		return
	var angles_in: Array = params["angles"]
	if angles_in.size() != JOINT_COUNT:
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"'angles' must have exactly %d entries" % JOINT_COUNT,
			{ "got": angles_in.size() })
		return
	var angles_rad: Array = []
	angles_rad.resize(JOINT_COUNT)
	for i in range(JOINT_COUNT):
		angles_rad[i] = deg_to_rad(float(angles_in[i]))
	if not robot.set_joint_angles(angles_rad):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"Failed to set joint angles")
		return
	ipc_bridge.send_response(correlation_id, _joints_snapshot())
	_emit_joints_changed()

func _handle_set_base_position(params: Dictionary, correlation_id: String) -> void:
	if not _require_robot(correlation_id):
		return
	var x: float = float(params.get("x", 0.0))
	var y: float = float(params.get("y", 0.0))
	var z: float = float(params.get("z", 0.0))
	if not robot.set_base_position(Vector3(x, y, z)):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"Failed to set base position")
		return
	ipc_bridge.send_response(correlation_id, {
		"base_position": _vec3_to_dict(robot.get_base_position()),
		"time_ms": Time.get_ticks_msec()
	})

func _handle_set_tool(params: Dictionary, correlation_id: String) -> void:
	if not _require_robot(correlation_id):
		return
	if not params.has("path") and not params.has("tool_path"):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"set_tool requires 'path' (PackedScene path, empty string, or 'none')")
		return

	var tool_path: String = str(params.get("path", params.get("tool_path", "")))
	var tool_id: String = str(params.get("id", params.get("tool_id", "")))
	if not robot.set_tool_from_path(tool_path, tool_id):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"Failed to set tool",
			{ "path": tool_path, "id": tool_id })
		return

	ipc_bridge.send_response(correlation_id, {
		"tool": robot.get_tool_state(),
		"time_ms": Time.get_ticks_msec()
	})

func _handle_set_camera_target(params: Dictionary, correlation_id: String) -> void:
	if camera_controller == null:
		ipc_bridge.send_error(correlation_id, "camera_unavailable",
			"Camera controller is not initialised")
		return

	var object_name: String = str(params.get("object", params.get("name", params.get("node", "")))).strip_edges()
	if object_name == "":
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"set_camera_target requires 'object' (node name or path)")
		return

	var target_node: Node = _find_node_by_name_or_path(object_name)
	if target_node == null:
		ipc_bridge.send_error(correlation_id, "not_found",
			"Object not found: %s" % object_name,
			{ "object": object_name })
		return
	if not (target_node is Node3D):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"Object is not a Node3D: %s" % object_name,
			{ "object": object_name, "path": str(target_node.get_path()) })
		return

	var has_zoom := params.has("zoom") or params.has("distance")
	var zoom: float = -1.0
	if params.has("zoom"):
		zoom = float(params["zoom"])
	elif params.has("distance"):
		zoom = float(params["distance"])
	if has_zoom and zoom <= 0.0:
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"'zoom' must be a positive value when provided",
			{ "zoom": zoom })
		return

	var duration: float = float(params.get("duration", 0.0))
	if duration < 0.0:
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"'duration' must be zero or positive when provided",
			{ "duration": duration })
		return

	var curve: String = "smooth"
	if params.has("curve"):
		curve = str(params["curve"])
	elif params.has("interpolation_curve"):
		curve = str(params["interpolation_curve"])
	elif params.has("interpolation"):
		curve = str(params["interpolation"])
	elif params.has("ease"):
		curve = str(params["ease"])
	curve = camera_controller.normalize_interpolation_curve(curve)
	if not camera_controller.is_interpolation_curve_supported(curve):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"Unsupported interpolation curve: %s" % curve,
			{ "curve": curve })
		return

	var target_3d := target_node as Node3D
	if not _focus_camera_target(target_3d, zoom, duration, curve):
		ipc_bridge.send_error(correlation_id, "invalid_request",
			"Failed to focus camera",
			{ "object": object_name })
		return

	ipc_bridge.send_response(correlation_id, {
		"object": object_name,
		"path": str(target_node.get_path()),
		"target_position": _vec3_to_dict(target_3d.global_position),
		"animation": {
			"duration": duration,
			"curve": curve
		},
		"camera": _camera_snapshot(),
		"time_ms": Time.get_ticks_msec()
	})

# ---- Helpers --------------------------------------------------------------

func _require_robot(correlation_id: String) -> bool:
	if robot == null or not robot.is_ready():
		ipc_bridge.send_error(correlation_id, "robot_unavailable",
			"GP400 robot is not initialised")
		return false
	return true

func _angles_deg() -> Array:
	var out: Array = []
	out.resize(JOINT_COUNT)
	var rads: Array = robot.get_joint_angles()
	for i in range(JOINT_COUNT):
		out[i] = rad_to_deg(float(rads[i]))
	return out

func _joints_snapshot() -> Dictionary:
	return {
		"angles_deg": _angles_deg(),
		"base_position": _vec3_to_dict(robot.get_base_position()),
		"tool": robot.get_tool_state(),
		"time_ms": Time.get_ticks_msec()
	}

func _vec3_to_dict(v: Vector3) -> Dictionary:
	return { "x": v.x, "y": v.y, "z": v.z }

func _emit_joints_changed() -> void:
	ipc_bridge.send_event("joints_changed", _joints_snapshot())

func _camera_snapshot() -> Dictionary:
	var snapshot: Dictionary = {
		"position": _vec3_to_dict(camera_controller.global_position),
		"focus_position": _vec3_to_dict(camera_controller.get_focus_position()),
		"focus_distance": camera_controller.get_focus_distance(),
		"projection": camera_controller.get_projection_name()
	}
	if camera_controller.projection == Camera3D.PROJECTION_PERSPECTIVE:
		snapshot["fov"] = camera_controller.fov
	else:
		snapshot["size"] = camera_controller.size
	return snapshot

func _focus_camera_target(target: Node3D, zoom: float = -1.0, duration: float = 0.0, curve: String = "smooth") -> bool:
	if camera_controller == null or target == null:
		return false
	return camera_controller.focus_node(target, zoom, duration, curve)

func _find_node_by_name_or_path(object_name: String) -> Node:
	var path := NodePath(object_name)
	var node := get_node_or_null(path)
	if node != null:
		return node

	var scene := get_tree().current_scene
	if scene != null:
		node = scene.get_node_or_null(path)
		if node != null:
			return node
		return _find_node_by_exact_name(scene, object_name)

	return _find_node_by_exact_name(get_tree().root, object_name)

func _find_node_by_exact_name(root: Node, object_name: String) -> Node:
	if root.name == object_name:
		return root
	for child in root.get_children():
		var found := _find_node_by_exact_name(child, object_name)
		if found != null:
			return found
	return null

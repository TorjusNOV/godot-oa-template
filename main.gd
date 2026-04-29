extends Node

## Template main scene script.
##
## Wires the ProjectIpcBridge to a method dispatcher and shows the minimal
## pattern for handling app requests, sending responses/errors, and pushing
## events. Replace or extend `_on_request` with your project's API.

const SCHEMA_VERSION: int = 1

@onready var ipc_bridge: ProjectIpcBridge = $ProjectIPCBridge

func _ready() -> void:
	if ipc_bridge == null:
		push_error("ProjectIPCBridge node not found at $ProjectIPCBridge")
		return

	ipc_bridge.request_received.connect(_on_request)
	ipc_bridge.bridge_connected.connect(_on_bridge_connected)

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
		_:
			ipc_bridge.send_error(
				correlation_id,
				"method_not_found",
				"Unknown method: %s" % method,
				{ "method": method }
			)

func _get_state() -> Dictionary:
	# Stub state snapshot. Extend with whatever your project should expose.
	return {
		"schema_version": SCHEMA_VERSION,
		"app_id": ipc_bridge.app_id,
		"route": ipc_bridge.route,
		"project_name": str(ProjectSettings.get_setting("application/config/name", "")),
		"time_ms": Time.get_ticks_msec()
	}

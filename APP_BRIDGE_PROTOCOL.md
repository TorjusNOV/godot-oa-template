# App Bridge Protocol

This document defines the application-level protocol used to talk to this Godot
project from a WinCC OA EWO through GodotManager.

The transport-level control protocol, such as process lifecycle, window handles,
resize, focus, pause, resume, and quit, is owned by GodotManager and documented
in its `IPC_PROTOCOL.md`. This file documents only the app plane that rides on
the same WebSocket.

This project exposes the route `godot-rtx`.

## Transport

- Localhost WebSocket plus UTF-8 JSON.
- Manager endpoint: `ws://127.0.0.1:6100`.
- GodotManager is the WebSocket server.
- This Godot project is a WebSocket client.
- App-plane message `type` values are prefixed with `app_`.
- Manager validates app envelope fields and routes `payload` as opaque JSON.

## Roles

- **GodotEWO**: WinCC OA-side app client. Sends `app_request` and consumes
  `app_response`, `app_error`, and `app_event`.
- **Godot project**: app server. Registers with `app_hello`, handles
  `app_request` by `method`, replies with `app_response` or `app_error`, and may
  push `app_event`.
- **GodotManager**: stateless router. Routes by `route` and active project
  instance, enforces limits and timeouts, and cleans up on lifecycle changes.

## Envelope

All app frames are JSON objects.

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "session_id": "ewo-42",
  "project_instance_id": "mgr-proc-1734",
  "correlation_id": "8b74b6c8-8f67-4aa1-88a4-9a605f7be6fe",
  "method": "ping",
  "payload": {
    "schema_version": 1,
    "params": {}
  }
}
```

Required envelope fields:

- `type`: one of `app_hello`, `app_request`, `app_response`, `app_event`,
  `app_error`.
- `route`: app route string. This project uses `godot-rtx`.
- `correlation_id`: required for `app_request`, `app_response`, and `app_error`.
  Optional for `app_event`.
- `method`: required for `app_request`.

Recommended envelope fields:

- `session_id`: widget session identity.
- `project_instance_id`: current manager project runtime instance identity.
- `ts_ms`: sender timestamp.
- `timeout_ms`: requester timeout hint.

## Payload Contract

`app_hello.payload`:

- `schema_version`: integer.
- `app_id`: string.
- `project_name`: string.
- `project_path`: string.

`app_request.payload`:

- `schema_version`: integer.
- `params`: object. If omitted or non-object, the current bridge treats it as
  `{}`.

`app_response.payload`:

- `schema_version`: integer.
- `result`: object, array, or scalar.

`app_error.payload`:

- `schema_version`: integer.
- `error`: `{ "code": string, "message": string, "data": any }`.

`app_event.payload`:

- `schema_version`: integer.
- `event`: string.
- `data`: any.

## Handshake

When the bridge connects, this project registers itself with GodotManager:

```json
{
  "type": "app_hello",
  "route": "godot-rtx",
  "payload": {
    "schema_version": 1,
    "app_id": "godot-rtx",
    "project_name": "GodotOA-RTX",
    "project_path": "C:/path/to/godot-rtx/"
  }
}
```

After the socket is connected, the project emits a `ready` app event.

## Common Types

### `Vector3Dict`

```json
{ "x": 0.0, "y": 0.0, "z": 0.0 }
```

### `ToolState`

```json
{
  "mounted": true,
  "id": "dope_stabber",
  "path": "res://scenes/tools/dope_stabber.tscn"
}
```

When no tool is mounted, `mounted` is `false` and `id` / `path` are empty
strings.

### `CameraState`

```json
{
  "position": { "x": 2.4, "y": 3.0, "z": 3.0 },
  "focus_position": { "x": 0.0, "y": 0.0, "z": 0.0 },
  "focus_distance": 4.8,
  "projection": "orthogonal",
  "size": 4.805
}
```

Fields:

- `position`: camera world position.
- `focus_position`: world-space point the camera controller is focused on.
- `focus_distance`: distance from camera to focus point along the view axis.
- `projection`: `perspective`, `orthogonal`, `frustum`, or `unknown`.
- `fov`: present for perspective cameras.
- `size`: present for orthogonal/frustum cameras.

## Route API: `godot-rtx`

This route is implemented by `scripts/main.gd`. It controls the Yaskawa GP400
robot scene, mounted tool scenes, and the main camera.

Angle units on the wire are degrees. The bridge converts to radians internally
before applying joint transforms.

Joint indices:

- `0`: J1, base swing.
- `1`: J2.
- `2`: J3.
- `3`: J4.
- `4`: J5.
- `5`: J6, tool roll.

### `ping`

Health check.

`payload.params`: none.

Success result:

- `ok`: `true`.
- `time_ms`: engine tick time in milliseconds.

Example request:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-ping",
  "method": "ping",
  "payload": {
    "schema_version": 1,
    "params": {}
  }
}
```

Example response:

```json
{
  "type": "app_response",
  "route": "godot-rtx",
  "correlation_id": "c-ping",
  "payload": {
    "schema_version": 1,
    "result": {
      "ok": true,
      "time_ms": 123456
    }
  }
}
```

### `get_state`

Returns project identity, robot state, mounted tool state, and camera focus.

`payload.params`: none.

Success result:

- `schema_version`: integer.
- `app_id`: string.
- `route`: string.
- `project_name`: string.
- `time_ms`: engine tick time in milliseconds.
- `joints_deg`: array of 6 numbers, degrees, when the robot is ready.
- `base_position`: `Vector3Dict`, when the robot is ready.
- `tool`: `ToolState`, when the robot is ready.
- `camera`: `CameraState`, when the camera is ready.

Example request:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-state",
  "method": "get_state",
  "payload": {
    "schema_version": 1,
    "params": {}
  }
}
```

Example result:

```json
{
  "schema_version": 1,
  "app_id": "godot-rtx",
  "route": "godot-rtx",
  "project_name": "GodotOA-RTX",
  "time_ms": 123456,
  "joints_deg": [0, -30, 45, 0, 60, 0],
  "base_position": { "x": 0, "y": 0, "z": 0 },
  "tool": {
    "mounted": true,
    "id": "dope_stabber",
    "path": "res://scenes/tools/dope_stabber.tscn"
  },
  "camera": {
    "position": { "x": 2.4, "y": 3.0, "z": 3.0 },
    "focus_position": { "x": 0, "y": 0, "z": 0 },
    "focus_distance": 4.8,
    "projection": "orthogonal",
    "size": 4.805
  }
}
```

### `set_joint`

Sets a single joint angle.

`payload.params`:

- `index`: integer, `0..5`.
- `angle`: number, degrees.

Success result: same shape as `get_joints`.

Errors:

- `invalid_request`: missing `index` or `angle`, index out of range, or joint
  application failed.
- `robot_unavailable`: robot scene is not initialised.

Example request:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-joint",
  "method": "set_joint",
  "payload": {
    "schema_version": 1,
    "params": {
      "index": 1,
      "angle": -45.0
    }
  }
}
```

### `set_joints`

Sets all 6 joint angles at once.

`payload.params`:

- `angles`: array of exactly 6 numbers, degrees, indexed
  `[J1, J2, J3, J4, J5, J6]`.

Success result: same shape as `get_joints`.

Errors:

- `invalid_request`: `angles` missing, not an array of length 6, or joint
  application failed.
- `robot_unavailable`: robot scene is not initialised.

Example request:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-joints",
  "method": "set_joints",
  "payload": {
    "schema_version": 1,
    "params": {
      "angles": [0, -30, 45, 0, 60, 0]
    }
  }
}
```

### `get_joints`

Returns the current joint angles, base position, mounted tool state, and time.

`payload.params`: none.

Success result:

- `angles_deg`: array of 6 numbers, degrees.
- `base_position`: `Vector3Dict`.
- `tool`: `ToolState`.
- `time_ms`: engine tick time in milliseconds.

Example request:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-get-joints",
  "method": "get_joints",
  "payload": {
    "schema_version": 1,
    "params": {}
  }
}
```

Example result:

```json
{
  "angles_deg": [0, -30, 45, 0, 60, 0],
  "base_position": { "x": 0, "y": 0, "z": 0 },
  "tool": {
    "mounted": true,
    "id": "dope_stabber",
    "path": "res://scenes/tools/dope_stabber.tscn"
  },
  "time_ms": 123456
}
```

### `set_base_position`

Moves the robot `Base` node in scene-local coordinates.

`payload.params`:

- `x`: number. Defaults to `0.0` when omitted.
- `y`: number. Defaults to `0.0` when omitted.
- `z`: number. Defaults to `0.0` when omitted.

Send all three coordinates unless resetting omitted axes to zero is intended.

Success result:

- `base_position`: `Vector3Dict`.
- `time_ms`: engine tick time in milliseconds.

Errors:

- `invalid_request`: base position application failed.
- `robot_unavailable`: robot scene is not initialised.

Example request:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-base",
  "method": "set_base_position",
  "payload": {
    "schema_version": 1,
    "params": {
      "x": 1.25,
      "y": 0.0,
      "z": -0.5
    }
  }
}
```

### `set_tool`

Mounts or clears an end effector scene on the GP400 `ToolFlange`.

Tools are separate `Node3D`-rooted `PackedScene` files, typically stored under
`res://scenes/tools/`. The robot controller instances the scene under
`ToolFlange`, so tools can be swapped without editing the GP400 scene.

`payload.params`:

- `path`: `res://` path to a tool `.tscn`. Use `""` or `"none"` to clear the
  current tool.
- `tool_path`: alias for `path`.
- `id`: optional display/lookup id for the mounted tool.
- `tool_id`: alias for `id`.

Success result:

- `tool`: `ToolState`.
- `time_ms`: engine tick time in milliseconds.

Errors:

- `invalid_request`: missing path, non-`res://` path, path does not exist, path
  is not a `PackedScene`, scene root is not `Node3D`, or tool application
  failed.
- `robot_unavailable`: robot scene is not initialised.

Example mount request:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-tool",
  "method": "set_tool",
  "payload": {
    "schema_version": 1,
    "params": {
      "path": "res://scenes/tools/dope_stabber.tscn",
      "id": "dope_stabber"
    }
  }
}
```

Example clear request:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-clear-tool",
  "method": "set_tool",
  "payload": {
    "schema_version": 1,
    "params": {
      "path": "none"
    }
  }
}
```

### `set_camera_target`

Pans the camera so it looks at a named `Node3D`.

Alias method: `focus_camera`.

The target can be supplied by exact node name or by node path relative to the
main scene. Node paths are attempted first; exact recursive name lookup is used
as a fallback.

The same behavior is also available inside Godot as:

```gdscript
set_camera_target(
    object_name: String,
    zoom: float = -1.0,
    duration: float = 0.0,
    curve: String = "smooth"
)
```

`payload.params`:

- `object`: node name or path.
- `name`: alias for `object`.
- `node`: alias for `object`.
- `zoom`: optional positive camera zoom value.
- `distance`: alias for `zoom`.
- `duration`: optional animation duration in seconds. Defaults to `0.0`, which
  applies the camera move immediately.
- `curve`: optional interpolation curve name. Defaults to `smooth`.
- `interpolation_curve`, `interpolation`, `ease`: aliases for `curve`.

Zoom behavior:

- Perspective camera: `zoom` means camera distance in world units.
- Orthogonal/frustum camera: `zoom` means `Camera3D.size`.
- If `zoom` / `distance` is omitted, the current focus distance or camera size
  is preserved.

Supported interpolation curves:

- `linear`
- `smooth`
- `ease_in`
- `ease_out`
- `ease_in_out`
- `quad_in`
- `quad_out`
- `quad_in_out`
- `cubic_in`
- `cubic_out`
- `cubic_in_out`

Aliases: `sine_in`, `sine_out`, and `sine_in_out`.

If a camera focus animation is running and the user pans or zooms manually, the
animation is cancelled and manual control takes over.

For animated moves, the response is sent after the animation has been started,
not after it finishes. The returned `camera` snapshot represents the state at
response time.

Success result:

- `object`: requested object name/path.
- `path`: resolved Godot node path.
- `target_position`: `Vector3Dict`, world position.
- `animation`: `{ "duration": number, "curve": string }`.
- `camera`: `CameraState`.
- `time_ms`: engine tick time in milliseconds.

Errors:

- `invalid_request`: missing `object`, target is not `Node3D`, non-positive
  `zoom` / `distance`, negative `duration`, unsupported `curve`, or focus
  operation failed.
- `not_found`: no node matched the requested object.
- `camera_unavailable`: camera controller is not initialised.

Example request by node name:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-camera-name",
  "method": "set_camera_target",
  "payload": {
    "schema_version": 1,
    "params": {
      "object": "DopeStabber",
      "zoom": 3.5,
      "duration": 0.75,
      "curve": "ease_in_out"
    }
  }
}
```

Example request by node path:

```json
{
  "type": "app_request",
  "route": "godot-rtx",
  "correlation_id": "c-camera-path",
  "method": "focus_camera",
  "payload": {
    "schema_version": 1,
    "params": {
      "node": "GP400/Base/Joint1/Joint2/Joint3",
      "distance": 5.0,
      "duration": 1.2,
      "interpolation_curve": "cubic_out"
    }
  }
}
```

## Events

### `ready`

Emitted when the bridge connects to the manager and the project is ready to
receive app requests.

`payload.event`: `ready`.

`payload.data`:

- `schema_version`: integer.
- `time_ms`: engine tick time in milliseconds.

Example:

```json
{
  "type": "app_event",
  "route": "godot-rtx",
  "payload": {
    "schema_version": 1,
    "event": "ready",
    "data": {
      "schema_version": 1,
      "time_ms": 123456
    }
  }
}
```

### `joints_changed`

Emitted after a successful `set_joint` or `set_joints` request.

`payload.event`: `joints_changed`.

`payload.data`: same shape as the `get_joints` result.

Example:

```json
{
  "type": "app_event",
  "route": "godot-rtx",
  "payload": {
    "schema_version": 1,
    "event": "joints_changed",
    "data": {
      "angles_deg": [0, -30, 45, 0, 60, 0],
      "base_position": { "x": 0, "y": 0, "z": 0 },
      "tool": {
        "mounted": true,
        "id": "dope_stabber",
        "path": "res://scenes/tools/dope_stabber.tscn"
      },
      "time_ms": 123456
    }
  }
}
```

## Error Codes

Manager-originated app errors may include:

- `invalid_envelope`.
- `route_unavailable`.
- `timeout`.

Project-originated app errors currently include:

- `invalid_request`: required field missing, malformed input, invalid target, or
  requested operation failed.
- `method_not_found`: unknown request method.
- `robot_unavailable`: robot controller is not ready.
- `camera_unavailable`: camera controller is not ready.
- `not_found`: requested node/object was not found.

Reserved for future use:

- `unsupported_schema`: schema version is not handled. The current bridge
  carries `schema_version = 1` but does not reject other versions.

Example error:

```json
{
  "type": "app_error",
  "route": "godot-rtx",
  "correlation_id": "c-camera-name",
  "payload": {
    "schema_version": 1,
    "error": {
      "code": "not_found",
      "message": "Object not found: MissingNode",
      "data": {
        "object": "MissingNode"
      }
    }
  }
}
```

## Versioning

- App payloads use `schema_version`.
- Current schema version: `1`.
- Bump `SCHEMA_VERSION` in `scripts/main.gd` and `schema_version` on the
  `ProjectIPCBridge` node if a breaking payload change is introduced.
- Unknown methods return `method_not_found`.

## Security and Limits

- Bind the manager endpoint to `127.0.0.1`.
- Reject non-JSON and oversized frames at the manager boundary.
- Recommended request timeout: 2 to 5 seconds, configurable on the EWO side.
- Manager should enforce message size limits, rate limits, and request
  correlation cleanup.

## Implementation Notes

- App bridge transport: `scripts/project_ipc_bridge.gd`.
- Route dispatcher and method handlers: `scripts/main.gd`.
- Robot controller: `scripts/robots/gp400_controller.gd`.
- Main scene route/app id override: `scenes/main.tscn`.
- Tool scenes should be `Node3D`-rooted `.tscn` files under `scenes/tools/`.

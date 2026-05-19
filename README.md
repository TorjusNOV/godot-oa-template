# GodotOA RTX

Godot 4.6 project for the WinCC OA + Godot pipeline. It hosts a Yaskawa GP400 robot scene, exposes it over the App Bridge route `godot-rtx`, and keeps robot assets, scripts, materials, and scenes in separate folders.

For the full envelope contract and route API, see [APP_BRIDGE_PROTOCOL.md](APP_BRIDGE_PROTOCOL.md).

## Project Layout

| Path | Purpose |
| --- | --- |
| [scenes/main.tscn](scenes/main.tscn) | Main scene with bridge, GP400 instance, environment, and camera. |
| [scenes/robots/gp400.tscn](scenes/robots/gp400.tscn) | GP400 robot scene. The root node owns the `GP400Controller` script. |
| [scenes/tools/](scenes/tools) | Runtime-loadable end effector tool scenes. |
| [scripts/main.gd](scripts/main.gd) | App Bridge method dispatcher for robot control. |
| [scripts/robots/gp400_controller.gd](scripts/robots/gp400_controller.gd) | Joint, base, and tool mounting controller. |
| [scripts/project_ipc_bridge.gd](scripts/project_ipc_bridge.gd) | Generic App Bridge WebSocket client. |
| [assets/models/robots/gp400.glb](assets/models/robots/gp400.glb) | Source GP400 model asset. |
| [materials/robots/gp400/](materials/robots/gp400) | GP400 material resources. |

## Tool Mounting

End effectors should be separate scenes, not embedded in the GP400 scene. Add each tool as a `Node3D`-rooted `.tscn` under `scenes/tools/`, then call the `set_tool` bridge method with its `res://` path. The controller instances the scene under the robot's `ToolFlange` node, so tools can be swapped without editing the robot model.

Example payload:

```json
{
  "method": "set_tool",
  "payload": {
    "schema_version": 1,
    "params": {
      "path": "res://scenes/tools/gripper.tscn",
      "id": "gripper"
    }
  }
}
```

Use an empty `path` or `"none"` to clear the mounted tool.

## Built-In Route Methods

- `ping` returns `{ ok, time_ms }`.
- `get_state` returns bridge identity, robot joint angles, base position, mounted tool state, and camera focus.
- `set_joint` sets one joint angle in degrees.
- `set_joints` sets all six joint angles in degrees.
- `get_joints` returns joint angles, base position, and mounted tool state.
- `set_base_position` moves the robot base in scene-local coordinates.
- `set_tool` mounts or clears an end effector scene on `ToolFlange`.
- `set_camera_target` pans the camera to a named `Node3D`; optional `zoom` sets perspective distance or orthographic size, and optional `duration` / `curve` animate the move.

The main scene script also exposes `set_camera_target(object_name, zoom := -1.0, duration := 0.0, curve := "smooth")` for local GDScript calls.

## Running

Open the folder in Godot 4.6 and press F5. Without GodotManager running, the bridge will retry `ws://127.0.0.1:6100`; that is expected for standalone work.

For embedded WinCC OA use, start GodotManager pointing at this project and configure the EWO route as `godot-rtx`.

## Conventions

- GP400 file paths use lowercase `gp400`.
- Godot project files that must remain at the root stay at the root: `project.godot`, `export_presets.cfg`, and repository metadata.
- Robot source assets live in `assets/`, reusable scene files in `scenes/`, scripts in `scripts/`, and materials in `materials/`.

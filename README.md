# GodotOA Template

A minimal Godot 4.6 project template for the **WinCC OA + Godot** pipeline. It ships a working App Bridge IPC client so a developer can fork, rename the route, and start adding methods immediately.

## How It Fits Together

This template is the **Godot project** in a three-piece pipeline:

- **GodotManager** — host process. Launches Godot, embeds its window into the WinCC OA panel, and acts as a localhost WebSocket router on `ws://127.0.0.1:6100`.
- **GodotEWO** — WinCC OA EWO widget. Connects to the manager and sends app requests on behalf of the panel script.
- **This project** — the Godot app. Connects to the manager as a WebSocket client, registers a `route`, handles `app_request` messages, and pushes `app_event` notifications.

```
WinCC OA panel ── EWO ──► GodotManager ──► Godot project (this template)
                ◄─────────              ◄──
```

For the full envelope contract and method conventions, see [APP_BRIDGE_PROTOCOL.md](APP_BRIDGE_PROTOCOL.md).

## What's In The Box

| Path | Purpose |
| --- | --- |
| [main.tscn](main.tscn) | Main scene. A `Node` root holding the `ProjectIPCBridge`. |
| [main.gd](main.gd) | Method dispatcher. Implements example `ping` / `get_state` and the `ready` event. |
| [project_ipc_bridge.gd](project_ipc_bridge.gd) | Generic `ProjectIpcBridge` node — WebSocket client, reconnect loop, `app_hello` registration, request parsing, response/error/event helpers. |
| [project.godot](project.godot) | Godot 4.6 config. Borderless window, Forward+ renderer, D3D12, Jolt physics. |
| [APP_BRIDGE_PROTOCOL.md](APP_BRIDGE_PROTOCOL.md) | Full app-plane protocol spec. |

## Requirements

- Godot **4.6** (Forward+ / D3D12 on Windows).
- For end-to-end testing: a built **GodotManager** binary and a WinCC OA project containing **GodotEWO**.

## Quickstart

### Run the project standalone

1. Open the folder in Godot 4.6.
2. Press **F5**.

The bridge will fail to connect (no manager running) and retry every 2 s. You should see:

```
[PROJECT_IPC] Failed to connect bridge: ws://127.0.0.1:6100 (err=...)
```

This is expected — the project is healthy; it's just waiting for a manager.

### Run the project under GodotManager

1. Start GodotManager pointing at this project (`--path <this-folder>` is what the EWO will request via `hello`).
2. Open a WinCC OA panel containing the GodotEWO widget configured for this project.
3. The Godot output should print `[PROJECT_IPC] Bridge connected` and the EWO should be able to issue `ping` and receive `{ ok: true, time_ms: ... }`.

## Customising This Template For Your Project

1. **Rename the route**. Open [main.tscn](main.tscn) (or the `ProjectIPCBridge` node in the editor) and change the `route` and `app_id` exports from `godot-oa-template` to your own slug (e.g. `my-feature-viewer`). The EWO must be configured with the same route.
2. **Update the project name**. In `project.godot`, set `application/config/name` to your project's name.
3. **Add methods**. Edit [main.gd](main.gd) and add new arms to the `match method:` block in `_on_request`. Reply with either:
   - `ipc_bridge.send_response(correlation_id, result)`
   - `ipc_bridge.send_error(correlation_id, code, message, data)`
4. **Push events** from anywhere with `ipc_bridge.send_event(event_name, data)`.
5. **Document your API** by extending [APP_BRIDGE_PROTOCOL.md](APP_BRIDGE_PROTOCOL.md) under a "Route API" section for your route.
6. **Bump `schema_version`** when making breaking payload changes (in both `main.gd` and the bridge node defaults).

## Built-in API

The template implements a minimal API to validate the round-trip:

- `ping` — returns `{ ok, time_ms }`.
- `get_state` — returns project identity (`schema_version`, `app_id`, `route`, `project_name`, `time_ms`).
- `ready` event — emitted on first successful bridge connection.

Full request/response shapes are in [APP_BRIDGE_PROTOCOL.md](APP_BRIDGE_PROTOCOL.md#template-route-api-route--godot-oa-template).

## Exporting

This template intentionally does **not** ship an `export_presets.cfg` — export paths are deployment-specific. To create one:

1. **Project → Export…** in Godot.
2. Add a Windows Desktop preset.
3. Set `export_path` to wherever your WinCC OA project expects the binary (typically a `bin/` folder under the WinCC OA project root).
4. Disable `binary_format/embed_pck` if you want to ship the `.pck` separately.

## Project Conventions

- Forward+ renderer, D3D12 backend on Windows.
- Jolt physics (3D).
- Borderless window with `expand` stretch — required for clean embedding under the manager.
- Boot splash disabled.

## See Also

- [APP_BRIDGE_PROTOCOL.md](APP_BRIDGE_PROTOCOL.md) — envelope, handshake, error codes, template API reference.
- GodotManager `IPC_PROTOCOL.md` — control-plane messages (process lifecycle, hwnd, resize, focus, project switch).

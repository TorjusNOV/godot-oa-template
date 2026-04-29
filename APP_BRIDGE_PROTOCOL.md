# App Bridge Protocol

This document defines the application-level protocol used to talk to a Godot project running under [GodotManager](../GodotOA/GodotManager) from a WinCC OA EWO ([GodotEWO](../GodotOA/GodotEWO)). It is the contract that this template implements out of the box.

The transport-level control protocol (process lifecycle, hwnd, resize, focus, etc.) is owned by GodotManager and documented in its `IPC_PROTOCOL.md`. This document describes only the **app plane** that rides on the same socket.

## Design Goals

- Keep GodotManager generic: lifecycle, hosting, routing — no project logic.
- Keep GodotEWO generic: UI-side transport and request orchestration — no project logic.
- Let each Godot project define its own API behind a shared envelope.
- Coexist on the existing manager WebSocket without disturbing control-plane traffic.

## Transport

- **Localhost WebSocket** + UTF-8 JSON.
- Manager endpoint: `ws://127.0.0.1:6100`.
- Manager is the WebSocket **server**; the Godot project is a WebSocket **client**.
- Single-socket coexistence rules:
  - Control-plane messages keep their existing `type` values (`hello`, `heartbeat`, `resize`, `focus`, `project`, `pause`, `resume`, `quit`, `ping`, …).
  - App-plane messages use `type` values prefixed with `app_`.
  - Manager validates app envelope fields and routes payload as opaque JSON.

## Logical Roles

- **GodotEWO** — app client from the WinCC OA side. Sends `app_request`, consumes `app_response` / `app_event` / `app_error`.
- **Godot project** (this template) — app server. Registers with `app_hello`, handles `app_request` by `method`, replies with `app_response` / `app_error`, optionally pushes `app_event`.
- **GodotManager** — stateless router. Routes by `route` and active project instance, enforces limits/timeouts, cleans up on lifecycle changes.

## Envelope

All app frames are JSON objects:

```json
{
  "type": "app_request",
  "route": "godot-oa-template",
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

- `type` — one of `app_hello` | `app_request` | `app_response` | `app_event` | `app_error`.
- `route` — app route string. This template uses `godot-oa-template` by default.
- `correlation_id` — required for `app_request`, `app_response`, `app_error`. Optional for `app_event`.
- `method` — required for `app_request`.

Recommended fields:

- `session_id` — widget session identity.
- `project_instance_id` — current manager project runtime instance identity.
- `ts_ms` — sender timestamp.
- `timeout_ms` — requester timeout hint (on `app_request`).

Manager treats `payload` as opaque JSON.

## Payload Contract

- `app_hello.payload`:
  - `schema_version`: integer
  - `app_id`: string
  - `project_name`: string (optional)
  - `project_path`: string (optional)
- `app_request.payload`:
  - `schema_version`: integer
  - `params`: object
- `app_response.payload`:
  - `schema_version`: integer
  - `result`: object | array | scalar
- `app_error.payload`:
  - `schema_version`: integer
  - `error`: `{ "code": string, "message": string, "data": any }`
- `app_event.payload`:
  - `schema_version`: integer
  - `event`: string
  - `data`: any

## Handshake

### 1) Project registers app capability

Godot project → Manager:

```json
{
  "type": "app_hello",
  "route": "godot-oa-template",
  "payload": {
    "schema_version": 1,
    "app_id": "godot-oa-template",
    "project_name": "GodotOA-Template"
  }
}
```

Manager → Godot project (acknowledgement, optional):

```json
{
  "type": "app_response",
  "route": "godot-oa-template",
  "correlation_id": "app-hello",
  "payload": {
    "schema_version": 1,
    "result": { "registered": true }
  }
}
```

### 2) EWO sends a request

GodotEWO → Manager → Godot project (`app_request`).

### 3) Project replies

Godot project → Manager → GodotEWO (`app_response` or `app_error`, carrying the original `correlation_id`).

## Routing Rules

- Manager routes app traffic by `route` and active project instance.
- Route matching is normalized by trimming whitespace and lowercasing route keys.
- Manager keeps a short-lived correlation map for request/response forwarding.
- Pending correlations are cleared on requester disconnect, timeout, or project switch.
- On project switch/teardown, route registrations for the old project instance are cleared.

## Reliability and Limits

- At-most-once delivery at transport level.
- Recommended request timeout: 2–5 s (EWO-configurable).
- Manager enforcement:
  - max message size (e.g. 256 KiB)
  - per-client rate limits
  - basic JSON validation at envelope level only

## Error Codes

Manager-originated `app_error` codes (envelope/routing failures):

- `invalid_envelope`
- `route_unavailable`
- `timeout`

Project-originated `app_error` codes:

- `invalid_request` — required field missing or malformed.
- `method_not_found` — unknown `method`.
- `unsupported_schema` — `schema_version` not handled by this project.
- Domain-specific codes — defined per route by the project.

## Versioning

- Control protocol is versioned independently by GodotManager (`hello.proto`).
- App payload uses `schema_version` per route. This template ships with `schema_version = 1`.
- Backward compatibility: unknown methods → `method_not_found`; unsupported schema → `unsupported_schema`.

## Security (Localhost Scope)

- Bind manager endpoint to `127.0.0.1` only.
- Reject non-JSON and oversized frames.
- Optional local token in envelope for hardening if needed.

---

## Template Route API (`route = "godot-oa-template"`)

This is the API implemented by this template out of the box. It exists to validate the round-trip between EWO and Godot. Replace these with your own methods (see "Adding your own methods" below).

### Methods

#### `ping`

Health check.

`payload.params`: none.

Success result (`app_response.payload.result`):

- `ok`: `true`
- `time_ms`: engine tick time in milliseconds

Example request:

```json
{
  "type": "app_request",
  "route": "godot-oa-template",
  "correlation_id": "d7165c3a-4f39-4d32-89f7-d08cb4cf0f97",
  "method": "ping",
  "payload": {
    "schema_version": 1,
    "params": {}
  }
}
```

Example success response:

```json
{
  "type": "app_response",
  "route": "godot-oa-template",
  "correlation_id": "d7165c3a-4f39-4d32-89f7-d08cb4cf0f97",
  "payload": {
    "schema_version": 1,
    "result": { "ok": true, "time_ms": 123456 }
  }
}
```

#### `get_state`

Returns a small snapshot of project identity. Stub implementation — extend in `main.gd` to return whatever your project should expose.

`payload.params`: none.

Success result (`app_response.payload.result`):

- `schema_version`: integer
- `app_id`: string
- `route`: string
- `project_name`: string
- `time_ms`: engine tick time in milliseconds

### Events

#### `ready`

Emitted once when the bridge connects to the manager and the project is ready to receive requests.

`payload.event`: `"ready"`

`payload.data`:

- `schema_version`: integer
- `time_ms`: engine tick time in milliseconds

Frame:

```json
{
  "type": "app_event",
  "route": "godot-oa-template",
  "payload": {
    "schema_version": 1,
    "event": "ready",
    "data": { "schema_version": 1, "time_ms": 123456 }
  }
}
```

### Errors emitted by this template

- `invalid_request` — missing `correlation_id` or `method` on an incoming `app_request`.
- `method_not_found` — `method` does not match any handler in `main.gd`.

---

## Adding Your Own Methods

1. Open `main.gd`.
2. Add a new `match` arm in `_on_request`:

   ```gdscript
   "do_thing":
       var thing: String = str(params.get("thing", ""))
       if thing == "":
           ipc_bridge.send_error(correlation_id, "invalid_request", "Missing 'thing'")
           return
       ipc_bridge.send_response(correlation_id, { "did": thing })
   ```

3. Push state changes from anywhere in your project:

   ```gdscript
   ipc_bridge.send_event("thing_changed", { "thing": thing, "time_ms": Time.get_ticks_msec() })
   ```

4. Document the method/event in this file under your own route section.
5. Bump `schema_version` (in `main.gd` and `project_ipc_bridge.gd`) when you make a breaking change.

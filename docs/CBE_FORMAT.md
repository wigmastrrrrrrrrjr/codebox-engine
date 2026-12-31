# Codebox Engine (CBE) Pack Format — Draft 0.1

A `.cbe` file is a signed, sandboxed addon archive for Codebox Engine. Packs can
contain CBL scripts, charts, images, audio, and other mod data. Packs are
untrusted input: the game must treat every `.cbe` as hostile until it has been
verified and loaded inside the sandbox.

Scriptable packs use **CBL (Codebox Lua)**, Codebox Engine's restricted modding
dialect and API. CBL is Lua-compatible source compiled by the host, but it is
not standard Lua: the standard runtime is replaced with a fixed CBL API surface
that can only access files inside the game's virtual filesystem.

> Draft status: the format is documented before implementation so addon authors
> and the runtime can be built against the same security model.

## 1. Archive layout

A `.cbe` is a ZIP archive with normalized forward-slash paths and no symlinks.

```text
my-addon.cbe
  manifest.json          required
  signature.json         required for published packs
  scripts/
    main.cbl             required for script packs
  data/
    ...
  assets/
    ...
```

Rules:

- Reject absolute paths, `..`, backslashes, and paths with invalid UTF-8.
- Reject symlinks and special files.
- Limit total uncompressed size, per-file size, entry count, and compression
  ratio (zip-bomb protection).
- File names are case-sensitive inside the pack. The host must not extract a
  pack into a shared filesystem root; use a virtual filesystem namespace keyed
  by the pack ID and content hash.

## 2. manifest.json

Example:

```json
{
  "schema": 1,
  "id": "example.my-addon",
  "name": "My Addon",
  "version": "1.0.0",
  "type": "script",
  "language": "cbl",
  "entry": "scripts/main.cbl",
  "api_version": "1.0",
  "min_game_version": "2.2.0",
  "author": "Your Name",
  "description": "A short description.",
  "license": "MIT",
  "capabilities": [
    "assets.read",
    "chart.events",
    "hud.overlay"
  ],
  "dependencies": [],
  "conflicts": [],
  "files": {
    "scripts/main.cbl": {
      "sha256": "hex...",
      "size": 1234
    }
  }
}
```

Required fields:

| Field | Meaning |
|---|---|
| `schema` | Format schema version. Current draft: `1`. |
| `id` | Reverse-DNS-style unique pack ID. |
| `name` | Display name. |
| `version` | Semantic version. |
| `type` | `script`, `content`, or `runtime`. |
| `language` | Required for `script` packs. Must be `"cbl"`. |
| `entry` | Required for `script` packs. Must be a relative path inside the pack. |
| `api_version` | CBE API version range. |
| `min_game_version` | Minimum Codebox Engine version. |
| `files` | SHA-256 and size for every payload file. |

Optional fields:

- `capabilities`: host features the pack may use. Default is none.
- `dependencies` / `conflicts`: pack IDs.
- `description`, `author`, `license`, `homepage`.
- `signature` metadata is stored in `signature.json`, not in the manifest.

Unknown fields must be ignored for forward compatibility. Unknown `capabilities`
must fail closed (deny the capability) rather than being treated as allowed.

## 3. Pack types

### `content`

Data-only: charts, images, audio, stages, skins. No executable script entry.
Loaded through the asset/data pipeline.

### `script`

Contains a CBL entrypoint and optional assets. CBL runs inside the sandboxed
runtime and can only call the documented CBL host APIs. The source file uses
the `.cbl` extension and Lua-compatible syntax, but the available globals and
libraries are the CBL subset only.

### `runtime`

Reserved for precompiled engine runtimes. A `runtime` pack describes an
existing compiled Android runtime add-on; it must not contain raw `.hx` source
or downloaded native libraries that the app tries to load from writable storage.
Runtime activation is handled by the host's restart controller.

## 4. CBL sandbox

**CBL (Codebox Lua)** is the only scripting language accepted by the CBE
runtime. It is a restricted Lua-compatible dialect whose host API is limited to
game-scoped operations. Scripts must be isolated from the host environment and
the device. Each pack gets its own CBL/Lua state.

### 4.0 File access boundary

CBL code can only access files inside the game's virtual filesystem. It cannot
open, read, write, list, or execute host/device files.

Allowed virtual roots are:

```text
game:   read-only base game assets and data
pack:   read-only files inside the current .cbe archive
save:   read/write only the current pack's namespaced save data
```

Rules:

- No host filesystem paths, absolute paths, `..` traversal, `file://`, or URLs.
- `game:` access is read-only.
- `pack:` access is read-only and scoped to the current pack ID/hash.
- Writes are only allowed through `cbl.save.*` into the pack's own namespace.
- The host resolves all virtual paths; CBL never receives real device paths.
- The VM has zero internet/network access (see 4.3).

### 4.1 Blocked globals / libraries

The host must not expose:

```text
os, io, package, require (unrestricted), dofile, loadfile,
debug, collectgarbage (host-sensitive usage), string.dump,
load/loadstring (raw), coroutine (unless explicitly sandboxed),
ffi, jit, newproxy, getfenv/setfenv (unless emulated safely)
```

Rules:

- Do not expose `sys`, `sys.io`, `sys.net`, `haxe`, `Reflect`, `openfl`,
  `lime`, `flixel`, Android Java classes, `Process`, sockets, or filesystem
  handles.
- Remove or replace `require` with a pack-scoped loader that can only load
  files from the current pack.
- Disable Lua bytecode loading by default. Load verified source and let the
  host compile it. If bytecode is ever supported, verify a versioned header and
  reject untrusted bytecode.
- Do not expose LuaJIT FFI. If LuaJIT is used for compatibility, compile with
  FFI disabled and verify the FFI library is absent from the sandbox.
- Do not pass host objects or userdata directly into Lua. Expose plain tables
  and validated host functions only.

### 4.2 Allowed standard library

Only safe, pure subsets should be exposed:

- `math`, `string`, `table`, `utf8` (if available)
- limited `tonumber`, `tostring`, `pairs`, `ipairs`, `next`
- a host-controlled `print`/log function with output quota

Any other library must be explicitly added in a future API version with its
own capability gate.

### 4.3 Network isolation — zero internet access

The Lua VM has **zero internet/network access**. This is not an opt-in
permission: no pack can request or receive network access.

The sandbox must not expose or provide any of the following:

```text
sockets, TCP/UDP, DNS, HTTP, HTTPS, WebSocket, WebRTC,
URL fetching, URLLoader, XMLHttpRequest, fetch(),
lime.net, sys.net, Android networking/intents, remote asset loading
```

Implementation requirements:

- No `network`, `http`, `fetch`, `download`, or `remote` capability exists.
- Any manifest capability beginning with `network`, `http`, `socket`, or
  `web` is rejected as unknown/forbidden.
- Lua host callbacks must not perform network requests on behalf of a pack.
- A pack cannot ask the host to fetch a URL, open an external page, or load
  remote assets. All assets must be inside the `.cbe` archive or already
  present in the pack's local virtual filesystem.
- Network operations such as multiplayer, engine catalog refresh, and mod
  downloads happen only in the shell/host before the Lua VM is started; the
  VM receives no networking handles or credentials.
- Do not expose Haxe/OpenFL/Lime networking classes or native FFI bindings.
- For defense in depth, the script runtime can run in a separate Android
  `isolatedProcess` with no app permissions and communicate with the game only
  through a validated IPC protocol. At minimum, the in-process Lua sandbox must
  have no network API surface.

### 4.4 Capabilities

Capabilities are opt-in and checked on every host API call:

```text
assets.read          read files inside the pack's virtual FS
chart.events         listen to song/chart events
input.read           observe gameplay input events
hud.overlay          draw overlays in the approved HUD layer
save.pack            read/write the pack's own namespaced save data
audio.play           request approved audio playback
```

Not allowed for v1:

- reading/writing arbitrary device files
- **any network/internet access (hard-denied, no capability)**
- launching apps/intents
- accessing contacts/device identifiers
- loading native code
- writing outside the pack's namespaced save area

### 4.5 Resource limits

The host must enforce per-pack limits:

- memory budget (e.g. 32 MB default; configurable per pack)
- instruction/time budget per update callback and per hook
- maximum Lua stack depth
- maximum string/table/byte allocation
- maximum number of timers/coroutines
- log output quota
- wall-clock timeout for load and hook execution

A pack that exceeds limits is unloaded and reported as failed; it must not take
down the game process.

### 4.6 CBL API surface (draft)

CBL scripts use a fixed `cbl` namespace. There are no raw file, OS, or network
globals.

```lua
cbl.version                     -- host API version string
cbl.log(level, message)         -- host-controlled log with quota
cbl.assets.exists(path)         -- virtual path: game:... or pack:...
cbl.assets.readText(path)       -- game-scoped virtual files only
cbl.assets.readBytes(path)      -- plain byte array/table, size-limited
cbl.assets.list(path)           -- list a virtual directory
cbl.save.get(key)               -- current pack's namespaced save only
cbl.save.set(key, value)        -- plain serializable values only
cbl.save.delete(key)
cbl.events.on(name, callback)   -- listen to approved events
```

Paths must use `game:` or `pack:` virtual roots. Host filesystem paths,
absolute paths, parent traversal, URLs, and arbitrary `require` paths are
rejected.

All API calls validate argument types, capability grants, pack ownership, and
resource limits before returning plain data. The API returns copies/tables, not
handles or userdata that could escape the sandbox.

## 5. Lifecycle hooks (draft API)

Script packs can optionally define these global functions:

```lua
function onLoad(ctx) end
function onUnload() end
function onUpdate(elapsed) end
function onSongStart(song) end
function onNoteHit(note) end
function onNoteMiss(note) end
function onBeat(beat) end
function onStep(step) end
function onDestroy() end
```

All hooks are optional. Errors are caught per hook and logged; a pack cannot
throw an uncaught error into the host.

`ctx` and event tables contain plain data only. The host must not leak raw
Flixel/OpenFL/Haxe objects through them.

## 6. Signing and verification

Published packs must be signed.

```json
{
  "algorithm": "ed25519",
  "key_id": "codebox-2026",
  "signature": "base64...",
  "signed_hash": "sha256 of canonical manifest.json + file hashes"
}
```

Verification order:

1. Check archive/path limits and extract to an isolated staging directory.
2. Verify every listed file's size and SHA-256.
3. Verify manifest signature with the trusted public key embedded in the app.
4. Verify `api_version` and `min_game_version`.
5. Check dependencies/conflicts and capabilities.
6. Only then expose the pack to the loader.

Unsigned packs:

- local developer packs may be allowed only with an explicit developer setting
- the user must see a warning
- the sandbox and capability restrictions still apply
- unsigned packs cannot be auto-installed from multiplayer lobbies

## 7. Host implementation checklist

The runtime must:

- create one Lua state per pack, not one shared global state
- install a custom allocator or memory tracker per state
- use a debug hook/instruction counter for timeouts
- use a restricted global environment with a fixed whitelist
- wrap every host callback so Lua errors and invalid types are caught
- expose a virtual filesystem rooted at the pack, not real paths
- never execute pack files by path on the host filesystem
- never `require`/import pack Lua from the game's normal module system
- never eval Haxe/HScript generated from pack input
- keep pack state isolated from save files except namespaced pack save data
- unload the Lua state completely when a pack is disabled

## 8. Example author workflow

```text
my-addon/
  manifest.json
  scripts/main.cbl
  assets/
```

Package:

```text
my-addon.cbe = zip(my-addon/)
```

The host exposes only the capabilities declared in `manifest.json`. A pack that
requests `io`/network/native access is rejected; those capabilities do not
exist in the CBE API.

## 9. Versioning

- `schema` changes only for breaking container changes.
- `api_version` changes when host API functions/semantics change.
- `min_game_version` lets packs declare the first compatible app release.
- The host should reject incompatible API versions with a clear UI error
  instead of attempting partial execution.

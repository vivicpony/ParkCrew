# PARK CREW toolchain

This file is the machine-specific development contract supplied by the project owner. These paths are not
guesses and must be used unless the owner explicitly changes them.

## Installed applications

| Tool | Version verified | Owner-provided location | Executable used by automation |
|---|---|---|---|
| Godot | 4.6.3 stable | `D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe` | `D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64_console.exe` |
| Blender | 5.2.0 LTS | `D:\Program Files\Blender Foundation\Blender 5.2` | `D:\Program Files\Blender Foundation\Blender 5.2\blender.exe` |
| Krita | 5.3.2.1 | `D:\Program Files\Krita (x64)` | `D:\Program Files\Krita (x64)\bin\krita.exe` |
| Audacity | 3.7.8 | `C:\Program Files\Audacity` | `C:\Program Files\Audacity\Audacity.exe` |
| Python | 3.14.5 | system installation | `python` |
| Node.js | 24.12.0 | system installation | `C:\Program Files\nodejs\node.exe` |
| Git LFS | 3.6.0 | Git installation | `git lfs` |

The Godot paths ending in `.exe` at the first level are directories created by archive extraction. The real
GUI and console executables are nested inside them. Automated commands must use the nested console binary.

## Local Godot documentation

The owner-provided offline manual is:

```text
D:\Projects\ParkCrew\reference\godot-docs-html-stable
```

The 2.3 GB generated HTML snapshot is a machine-local dependency and is intentionally excluded from Git.
Its required location and version contract are tracked here instead.

It is the primary reference for code, architecture, scene organization, resources, autoloads, multiplayer,
3D import, and other engine systems. Navigation starts at `index.html`. The current snapshot labels itself
as the Godot 4.7 branch while the project runs on Godot 4.6.3. Therefore:

1. Read the relevant local pages before designing or changing a system.
2. Verify version-sensitive APIs against Godot 4.6.3 by parsing/running the code.
3. Do not silently use a 4.7-only API.

Key local pages:

- `tutorials/best_practices/project_organization.html`
- `tutorials/best_practices/scene_organization.html`
- `tutorials/best_practices/autoloads_versus_regular_nodes.html`
- `tutorials/best_practices/node_alternatives.html`
- `tutorials/scripting/gdscript/static_typing.html`
- `tutorials/scripting/gdscript/gdscript_styleguide.html`
- `tutorials/networking/high_level_multiplayer.html`
- `tutorials/assets_pipeline/importing_3d_scenes/available_formats.html`
- `tutorials/editor/command_line_tutorial.html`

## Godot MCP

Codex uses `Erodenn/godot-mcp-runtime` registered as `[mcp_servers.godot]` in:

```text
C:\Users\krala\.codex\config.toml
```

The active configuration points `GODOT_PATH` to:

```text
D:/Projects/Godot/Godot_v4.6.3-stable_win64.exe/Godot_v4.6.3-stable_win64_console.exe
```

The MCP package is installed in:

```text
C:\Users\krala\.codex\mcp\godot-mcp-runtime
```

The current live Codex session and installed package both use version `3.1.2`. Do not replace MCP package
files while a Codex task is running: the in-memory server and its injected runtime bridge must have the same
version. A package update is a separate maintenance operation performed only before a new Codex process.

Available MCP capabilities used by this project include:

- project discovery and metadata;
- GDScript and scene validation through headless Godot;
- scene-tree and property inspection/editing;
- run/stop with captured output;
- runtime screenshots;
- simulated keyboard, mouse, and action input;
- live runtime inspection scripts;
- autoload and project-setting inspection.

MCP temporarily injects a runtime bridge and writes audit/screenshots below `.mcp/`. Both `.mcp/` and the
temporary root `mcp_bridge.gd` are ignored by Git. Every runtime QA sequence must end with `stop_project`,
then verify no bridge file remains.

Required MCP smoke sequence:

1. `get_project_info` must report Godot `4.6.3`.
2. `validate` all changed scripts and scenes.
3. `run_project(background: true)`.
4. Inspect `get_debug_output` and require zero runtime errors.
5. Exercise changed behavior with `simulate_input` or `run_script`.
6. Capture `take_screenshot` and inspect the visual result.
7. `stop_project`.
8. Run `tools/verify.ps1` and inspect `git status --short`.

## Godot command-line verification

From the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\verify.ps1
```

The script performs a headless import/parse pass and executes `res://tests/run_all.gd` using Godot 4.6.3.

Direct commands for diagnosis:

```powershell
$godot = 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64_console.exe'
& $godot --headless --path 'D:\Projects\ParkCrew' --editor --quit
& $godot --headless --path 'D:\Projects\ParkCrew' --script 'res://tests/run_all.gd'
```

## Blender pipeline

Blender is the canonical source editor for characters, rides, buildings, props, rigs, and animation.

- Source files: feature-owned `.blend` files, tracked with Git LFS.
- Runtime interchange: glTF 2.0 binary `.glb`, also tracked with Git LFS.
- Godot gameplay scene: a wrapper scene around the imported `.glb`; never edit generated import content.
- Apply transforms, check normals/backface culling, use predictable material nodes, and export a rest pose.
- Prefer primitive/convex collision shapes; triangle mesh collision is mainly for static environment.
- Lights and gameplay sockets are authored in Godot unless an import script explicitly owns them.
- Automated Blender work runs in background mode with Python scripts and must produce a render/turntable
  or import smoke test before an asset is accepted.

Basic verification:

```powershell
& 'D:\Program Files\Blender Foundation\Blender 5.2\blender.exe' --background --version
```

### Blender MCP

Codex uses [`djeada/blender-mcp-server`](https://github.com/djeada/blender-mcp-server), package version
`0.1.3`, pinned locally at commit `7eed33edf4aca2ab0ca84a6da27321f89f68b504`:

```text
C:\Users\krala\.codex\mcp\blender-mcp-server
```

The editable Python environment is `.venv` below that directory. Its stdio MCP executable is registered
as `[mcp_servers.blender]` in the Codex config. The Blender add-on is installed and enabled at:

```text
C:\Users\krala\AppData\Roaming\Blender Foundation\Blender\5.2\scripts\addons\blender_mcp_bridge
```

The add-on listens only on `127.0.0.1:9876`. A full stdio MCP handshake exposed 27 tools, and a live MCP
scene call opened the vertical-slice `.blend` file and returned metadata for 51 objects. Deterministic
source generation remains available through
`tools/blender/build_vertical_slice_assets.py`; MCP and scripted background exports share the same Blender
source-of-truth files.

## Krita and Audacity

Krita owns hand-authored or corrected 2D sources: UI illustrations, texture paintovers, masks, decals, and
marketing raster assets. Keep editable sources alongside exported runtime files and track large binaries via
Git LFS.

Audacity is available for recording cleanup, trimming, noise reduction, and prototype SFX. Runtime audio is
exported to an engine-supported format while editable/lossless masters remain separate.

Neither application replaces in-engine verification: textures must be checked under Godot lighting and audio
must be checked through Godot buses, spatial attenuation, and the accessibility mix.

### Krita MCP

Codex uses [`edithatogo/krita-cli`](https://github.com/edithatogo/krita-cli), package version `1.0.1`,
pinned locally at commit `8245fd4c92ed2b413cb975230891f4e8cda61d0a`:

```text
C:\Users\krala\.codex\mcp\krita-cli
```

Its FastMCP stdio server is registered as `[mcp_servers.krita]`. The Krita-side Python plugin is installed
under `%APPDATA%\krita\pykrita`, enabled in the `[python]` section of `kritarc`, and binds only to
`127.0.0.1:5678`. A full stdio MCP handshake exposed 54 tools; live verification returned plugin
`kritamcp` version `0.2.0`, protocol `1.0.0`, with a successful CLI health check. MCP Python environments
use the bundled Codex Python 3.12 runtime so their dependencies remain isolated from the system Python
installation.

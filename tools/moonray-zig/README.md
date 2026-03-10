# moonray-zig

`moonray-zig` is an experimental Zig control plane for OpenMoonRay that lives inside this forked worktree.

## What it does

- Validates a minimal scene file format (`.mz.json`)
- Emits deterministic `.rdla` scene data
- Finds `moonray` from `--moonray-bin`, `OPENMOONRAY_BIN`, a local built OpenMoonRay worktree, or `PATH`
- Runs `moonray -h` for health checks via `moonray-zig doctor`
- Dispatches a single local CPU render via `moonray-zig render`

## Commands

```bash
zig build run -- doctor
zig build run -- init-example scratch
zig build run -- render examples/basic.mz.json --out ./renders/basic.exr
```

If this `openmoonray` worktree has already been built locally, `doctor` and `render` will probe common build outputs such as `release/bin/moonray` before falling back to `PATH`.

`render` executes the upstream renderer as:

```bash
moonray -in <generated.rdla> -out <image.exr> -exec_mode scalar
```

## Scene format

The control-plane scene format is intentionally small. v1 supports:

- one camera
- diffuse materials
- sphere and plane primitives
- distant lights

See [examples/basic.mz.json](/Users/senik/Desktop/moonray-zig/upstream-openmoonray/tools/moonray-zig/examples/basic.mz.json) for a complete example.

## Direction

Zig is the first integration layer to build out:

- CLI, validation, orchestration, diagnostics, and wrapper UX belong here
- Lua is a reasonable later addition for lightweight scripting
- Rails should only appear later as a service/UI layer, not in the renderer-critical path

# Cad JSON formats

Cross-repo interchange contracts for Draft Studio (and later converters). **No CadKit package** — schemas live here; apps implement load/save against them.

| Format | Extension | Schema | Role |
|--------|-----------|--------|------|
| `novolis.cad` | `.cadjson` | [`novolis.cad.schema.json`](../schemas/cad/novolis.cad.schema.json) | Authoring: analytic sketch + solids, walls/spaces, layer ids, optional `shapeId` |
| `novolis.cad.blueprint` | `.cadblueprint.json` | [`novolis.cad.blueprint.schema.json`](../schemas/cad/novolis.cad.blueprint.schema.json) | Contextual companion: shells, walls, interiors, openings + smart sheets — see [smart-blueprint.md](./smart-blueprint.md) |
| `novolis.cad.layers` | `.cadlayers.json` | [`novolis.cad.layers.schema.json`](../schemas/cad/novolis.cad.layers.schema.json) | Reusable layer catalog (NCS / ISO 13567 / custom) |
| `novolis.cad.shape` | `.cadshapejson` | [`novolis.cad.shape.schema.json`](../schemas/cad/novolis.cad.shape.schema.json) | Shared appearance / material metadata (no geometry) |
| `novolis.cad.phys` | `.cadphys.json` | [`novolis.cad.phys.schema.json`](../schemas/cad/novolis.cad.phys.schema.json) | Extension: triangle meshes + colliders (sidecar or inline) |
| `novolis.cadspec` | `.cadspec` | [`novolis.cadspec.schema.json`](../schemas/cad/novolis.cadspec.schema.json) | Bounds and inventory for a `.cadjson`. Envelopes, levels, spaces, openings, and stations. Does not generate geometry. |
| `novolis.cad.atlas` | `.cadatlas.json` | [`novolis.cad.atlas.schema.json`](../schemas/cad/novolis.cad.atlas.schema.json) | Drawing-set companion: isolated sheet subjects, crops, bands, PNG and SVG pairs. Does not generate geometry. See [cad-atlas.md](./cad-atlas.md). |
| `novolis.cameras` | `<model-name>.cameras.json` | [`novolis.cameras.schema.json`](../schemas/cad/novolis.cameras.schema.json) | Named still cameras for render tasks. Pose, FOV, aspect, clip, and up. Not CAD geometry, layers, blueprints, or drawings. A render loads the scene once and writes one still per camera. |

The Calypso examples are schema fixtures only. Books owns vessel design. Completed plans describe historical implementations.

Examples: [`schemas/cad/examples/`](../schemas/cad/examples/) (`hull.*`, `calypso-toolkit-example.cadjson`, `classification.cadjson`, `classification-sailboat.cadjson`, `classification-car.cadjson`, `classification-house.cadjson`, `classification-apartment.cadjson`, `ncs-house.cadlayers.json`, `calypso-ship.cadlayers.json`).

## Shared conventions

- UTF-8 JSON, **camelCase**, indented objects, LF line endings
- Number arrays (`meshVertices`, `meshIndices`, `points`, `color`, recipe bags, and other `number[]` fields) are written compactly on one line. Readers accept either compact or expanded arrays.
- Omitted numeric defaults mean `0`. Omitted `visible` means `true`. `visible: false` is stored.
- `format` + `schemaVersion` (both start at `1`)
- Right-handed, **+Y up**, planar sketch on **XZ** (`y = 0`)
- SI meters (`linearUnit: "meter"`, `unitScaleMeters`); document `angleUnit` is **radians**. Leaf `swing.minDegrees` / `maxDegrees` / `degrees` are **degrees**.
- Vectors as `number[3]` = `[x, y, z]`; quaternions `[x, y, z, w]`
- Stable UUID entity / layer / shape / mesh ids
- Open `properties` bags for round-trip / app data
- Optional first-class `selections`: named working sets of entity ids. Readers also accept `properties.selections`.
- Optional document `environment`: `sunDirection` (toward the sun, Y-up), `sunIrradiance`, `skyColor`, and `skyStrength`. Raylib and Cycles both read this block. Omitted documents use default daylight.

### Lighting

A fixture entity owns the lens solid, material or `properties.emission` so the surface looks lit, and `intensity` in watts so the room is lit. `lightType` defaults to `area`. If a surface has emission and no intensity, renderers derive watts from emission and emitting area. If both exist, intensity is the authored power and emission is the look. Camera `fillWatts` stays readable on sibling cameras files and is ignored at render. No lamps means interiors stay dark except emissive spill; exteriors use sun and sky.

**Do not** store `CompiledScene`, BVH, or GPU buffers in these files.

### Cadspec bounds

A `.cadspec` states the allowed envelope and required inventory for one `.cadjson`. `CadSpec.Check` / `novolis-cad cadspec` fail when measured geometry leaves those bounds. `inside` requires the AABB to lie within min/max. `match` requires equality within tolerance. Scope `all` measures every entity with geometry. Scope `entities` measures the named list. Spaces key by name and optional level. Openings key by name and may state connects and clear size. Stations compare a named entity AABB midpoint on one axis. Emit writes measurements from the current document; design limits and stations still need to be stated.

## Authoring vs appearance vs tessellation

Sketch and solids stay **analytic** in `.cadjson` (lines, circles, boxes, **NURBS splines**, **walls**, **spaces**). Shared fill, stroke, and material presets live in `.cadshapejson` (or inline `shapes[]`) referenced by entity `shapeId` / wall `sides`. Tessellation is derived into `.cadphys.json` or at draw time.

### Walls and spaces (two-sided interiors)

- **`wall`** — directed baseline (`a`/`b` or `points`), `thickness`, `height`. Optional `sides.a` / `sides.b` each carry a `shapeId`. Optional `level` stacks plan geometry; generic CAD stores world Y. Load also accepts the previous key `deck`.
  - **Side A** = left of the directed baseline looking along `a→b` with world up `+Y` (right-hand rule). **Side B** = opposite.
  - Interior cameras pick the face whose outward normal points into the active space.
  - Fallback: entity `shapeId` / `color` / `material` when a side is omitted.
- **`space`** — closed footprint `points[]`, clear `height`, optional `floorShapeId` / `ceilingShapeId`. Used for zone fills and interior eye placement (centroid + eye height). Optional `level` stacks plan geometry; generic CAD stores world Y. Load also accepts the previous key `deck`.

Document `properties` conventions for multi-deck ships: `deckSpacingMeters`, `shipLoaMeters`, `beamMeters`, `heightMeters`.

### Layers, spaces, and tags (include / exclude)

Hierarchy (`parentId`, and optional `properties.semanticRegistry` assemblies/parts) is one grouping. Drawings and 3D renders also include or exclude on three independent axes:

| Axis | cadjson |
| --- | --- |
| **Layer** | `layers[]` + entity `layerId` |
| **Space** | `kind: "space"` entities; other entities set `spaceIds[]` |
| **Tag** | entity `tags[]` |

`CadClassificationQuery.Select` combines axes with AND. Within an axis, include lists are OR. An empty include list leaves that axis open.

A space may be split across layers when a view needs one layer at a time. Entities that bound two spaces list both ids in `spaceIds`.

The CAD engine selects any combination of these axes. The same query isolates a stairwell, a sailboat cabin, a car cabin, a house storey, or an apartment unit, with open and closed openings, on every layer or on one layer. `DrawingRequest.Classification` applies the filter to smart drawings. `CadSceneBridgeOptions.Classification` applies it to 3D tessellation. `novolis-cad select`, `draw`, `export`, and `blueprint` take the same `--space` / `--layer` / `--tag` filters.

Examples:

- [`classification.cadjson`](../schemas/cad/examples/classification.cadjson) — stairwell split across `L-1` / `L0` / `L1`
- [`classification-sailboat.cadjson`](../schemas/cad/examples/classification-sailboat.cadjson) — `CABIN` with companionway and forehatch
- [`classification-car.cadjson`](../schemas/cad/examples/classification-car.cadjson) — `CABIN` with driver and passenger doors
- [`classification-house.cadjson`](../schemas/cad/examples/classification-house.cadjson) — two-storey house stair and rooms
- [`classification-apartment.cadjson`](../schemas/cad/examples/classification-apartment.cadjson) — `UNIT-A` across `L1` / `L2`

Ship documents map these axes locally in `novolis-ship`: layers are decks, spaces are compartments, and tags mark frames, girders, and hatches.

### Engineering toolkit primitives (openings, ops, instances)

These additions keep `.cadjson` forward-compatible: apps may *store* the operation graph, but derive concrete `wall`/`space`/renderable solids in a later derivation step.

**C# package:** [`Novolis.Cad.Primitives`](https://github.com/Novolis-Platform/novolis-cad) (Avalonia-free DTOs). UI: `Novolis.Avalonia.Cad`.

- **`hooks[]`** (on any `entityBase`) — semantic anchors for runtime identification / camera targeting.
  - `id` (uuid), `tag` (string), `position` (vec3), optional `normal`, and optional `properties` bag.
- **`instance` / `arrayInstance`** — reusable placement of a prototype.
  - `instance`: `prototypeId` + `transform`.
  - `arrayInstance`: linear (`counts`×`spacing`) or radial (`axis` + `stepRadians` + `counts[0]`).
  - `realization`: `instances` (shared mesh), `separateCopies` (distinct meshes), or `fusedSolid` (one compound mesh).
- **`insert`** — placement of a self-contained unit file.
  - Required: `source` (relative `.cadjson` path) and `transform` (`center`, optional yaw `rotationY` in radians). Scale stays 1.
  - The unit file is an ordinary cadjson with its own origin. Resolve copies its entities into the parent, remaps ids, prefixes names, and applies the placement. Nested inserts resolve first.
  - The published document is still one `.cadjson`. Consumers do not chase the relative file after resolve.
  - `novolis-cad insert` writes the placement. `novolis-cad resolve` flattens it. `import --merge` copies a unit in immediately.
- **`opening`** — door/hatch/window/ramp/iris/sliding placed as a footprint (`footprint[]` polygon). Elevation comes from the footprint Y, or from optional `level` when the footprint is stored on the plan. Load also accepts the previous key `deck`.
  - Required: `openingType`, `height`, `footprint`.
  - Optional: `hostWallId`, `connectsSides` (`["A","B"]`), legacy `swing` (radians), and `leaves[]`.
  - A **door** is the opening assembly. Each **leaf** is a moving panel with `hinge`, `latch`, `hand` (`left`|`right`|`bottom`), `face` (`in`|`out`), and **swing**. Swing `mode` is `swing` (axis, direction, degrees, `0` closed) or `slide` (`travelMeters` and `percent`, `0` closed). Classic doors use one vertical-hinge leaf. French doors use two opposite leaves. A Bradley-style rear ramp is one bottom-hinged leaf about the sill. A single slider is one leaf. A double slider is two leaves that park opposite.
- **`elevator`** — shaft `footprint` plus a car. **`travel`** holds `min`, `max`, and `percent` (`0` at the lowest stop, `100` at the highest).
- Document **`states`** — named configurations over limited channels discovered from the live document. Channel kinds are `CadStateKind`: door and hatch leaves expose `Open` as a percent of the allowed sweep. Sliders expose `Slide`. Elevators expose `Travel`. Lights expose `Intensity`, `Dim`, and RGB `Color` channels in 0–1. Cycles uses the light `color` as lamp tint. A space exposes `Fill` as the visible percent of entities whose `spaceIds` include that space. Layers, entity visibility, and mannequin `CadMannequinPose`, height, yaw, and `CadMannequinJoint` values are also channels. `CadStates.Set` clamps to each channel limit and writes the live entity fields that tessellation and Cycles already read. Named snapshots live in `states.named`.
  - Ship pressure fields (in `properties`): `pressureClass`, `clearWidth`, `clearHeight`, `sillHeight`, `airtightWhenClosed`, `leafState` (`Closed`|`Open`), plus vacuum-assisted hatch fields `sealAssist` (`None`|`PressureAssist`), `hingeBias` (`Neutral`|`OpensInboard`), `sealFace` (`Neutral`|`Outboard`|`Inboard`). Libraries: `Novolis.Ship.Primitives` (`TagVacuumAssistedHatch`).
- **`pressureVolume`** — sealed gas volume membership. Ship `properties`: `atmosphereClass`, `pressureKPa`, `memberSpaceIds[]`, `hullEntityIds[]`.
- **`airlock`** — outer/inner hatch pair + vestibule. Ship `properties`: `vestibuleSpaceId`, `outerOpeningId`, `innerOpeningId`.
- Document `properties` ship metrics: `shipLoaMeters`, `beamMeters`, `heightMeters`, `deckSpacingMeters`, `forwardPerpendicularZ`.
- Document `properties` structure (optional): `structure.material`, `structure.bom`, `structure.mass` — plate stock / BOM / skin mass rollup via `Novolis.Ship.Structure`.
- **`weld`** — producer hint to merge operands that touch within tolerance.
  - Stack form: `inputId` / `sourceId` + `touchEpsilonMeters` (modifier on Mesh From Solid).
  - Legacy: `memberIds` (uuid[]), `touchEpsilonMeters`.
- **`boolean`** — evaluated solid set op between two operands (v1: AABB triangle filter, not full CSG).
  - Required: `operation` (`union|subtract|intersect`), `mode` (`region|solid`).
  - Operands: `leftId`/`rightId` and/or named `targetId`/`cutterId`.
- **`symmetry`** — mirror source about a plane; optional `mergeAtPlane`.
- **`connect`** — `memberIds` + `mode` (`group|joinMesh|compoundSolid|fuseSolid`); members resolve from evaluated CAD meshes when present.
- **`split`** — partition by `cuttingPlane` (v1) via `planePoint`/`normal`.
- **`meshFromSolid`** — adapter: `sourceId`, `linkMode` (`linked|detached|baked`).
- **`optimize`** / **`bridge`** — mesh modifier stack nodes (`inputId`).
- **`material`** / **`light`** / **`camera`** — Preview appearance nodes on the shared tree.
- **`mesh`** — stored triangle mesh (`meshVertices`, `meshIndices`).
- **`sketch`** — history sketch on a plane or named face (`center`/`planePoint`, `normal`, `axis`, `memberIds`, optional closed `points`). Child lines, circles, rects, relations, and driving dimensions parent to the sketch.
- **`sketchrelation`** — coincident, horizontal, vertical, parallel, perpendicular, equal, or concentric between sketch members.
- **`dimension`** — annotation or driving (`mode: driving`) size. Driving dimensions solve the parent sketch.
- **`extrude`** — boss or cut from `sourceId` sketch. `height` is depth. `operation` is `blind`, `throughAll`, or `midPlane`. A cut consumes `targetId`.
- **`revolve`** — boss or cut around `axis` through `center`. `height` is degrees.
- **`hole`** — circular cut on `targetId` at `center` along `normal`. `radius` is half the diameter. `mode: through` ignores depth; `blind` uses `height`.
- **`fillet`** / **`chamfer`** — dress-up on `targetId`. Fillet uses `radius`; chamfer uses `thickness`. Analytic boxes rebuild rounded or chamfered edges; other solids keep the parent mesh until a later kernel pass.
- **`mannequin`** — painter scale reference, default 1.80 m, not a solid. `center` is the floor point, `height` is stature, `rotationY` is yaw in degrees, `mode` is `stand|sit|crouch|reach`, and `joints` stores clamped human angles (`leftKnee`, `rightElbow`, `leftHipPitch`, …). Preview and scene export draw the capsule figure. Phys, mass, BOM, and collider validation skip it.
- **`space.flags`** (optional cache) — derivation results for enclosure/hollowness:
  - `enclosed` (boolean), `hollow` (boolean).
  - Intended for persistence so apps can render “enclosed yet hollow” compartments without re-running full topology analysis.

Workspaces over one document: **CAD** (exact solids), **Modeling** (mesh modifiers), **Preview** (look). Same hierarchy; different tools and selection modes.

### Mass, density, and BOM

Entity `material` is a name such as `steel`, `aluminum`, `oak`, or `concrete`. `CadMaterials` maps those names to kg/m³. `properties.density` overrides the named value. `CadMassProperties.Measure` reports mesh volume, area, mass, weight, centroid, and buoyancy in a chosen fluid. `CadMassProperties.Bom` writes one row per remaining solid. Space floor plates are omitted from a document rollup unless a space is named. `CadGeometryValidator.Validate` treats those remaining solids as colliders and reports missing meshes, empty volume, open or inverted winding, and pairwise intersections. Face contact is allowed. An opening may occupy its host wall.

### Shape resolution

Prefer `shapeId` (and wall `sides`) for shared looks so `.cadjson` stays lean.

1. Resolve shape from `shapesDocument` (`.cadshapejson`) or inline `shapes[]`
2. Apply `extensions.appearance` / `extensions.material`
3. Entity-level `style`, `color`, and `material` **win when set** (local overrides)

### Layer catalogs

Optional `layersDocument` points at a `.cadlayers.json` catalog. Document `layers[].name` should match catalog names.

- [`ncs-house.cadlayers.json`](../schemas/cad/examples/ncs-house.cadlayers.json) — NCS-style house starter
- [`calypso-ship.cadlayers.json`](../schemas/cad/examples/calypso-ship.cadlayers.json) — custom ship layers for Calypso Rev G dogfood

## Pipeline

```text
.cadlayers.json ──(name / catalogId)──► .cadjson
.cadshapejson   ──(shapeId / sides)──► .cadjson
.cadjson  →  Novolis.Cad.Evaluation (CadModelEvaluator / CadPhysExporter)  →  .cadphys.json (primitive colliders for intact box/sphere/cylinder; triangleMesh for cuts and stored meshes)
.cadjson  →  Novolis.Cad.SceneBridge.ToSceneDocument / SaveNov3dJson  →  .nov3djson (Novolis.Modeling.Scene)
.cadjson  →  (parametric tessellate in app)  →  SceneBuilder / CompiledScene
.cadjson  →  CadBlueprintProjector  →  .cadblueprint.json  →  smart HTML sheets (optional)
.cadjson  +  .cadatlas.json  →  Novolis.Cad.Atlas  →  PNG and SVG sheet pairs
.cadjson  ↔  STL / OBJ / tessellated STEP / DXF
```

CadBlueprint companion (walls / interiors / exteriors / openings + HTML sheets): [smart-blueprint.md](./smart-blueprint.md). Mesh scene graph schema: [`schemas/3d/novolis.scene.schema.json`](../schemas/3d/novolis.scene.schema.json) (`Novolis.Modeling.Scene` in novolis-modeling). 4D Studio stages linked models in [`schemas/3d/novolis.stage.schema.json`](../schemas/3d/novolis.stage.schema.json) (`.stage.json`).

**CAD Studio 3D:** authoring stays `.cadjson`; Model/Stage/render work on the bridged `.nov3djson`. Scene→Cad round-trip is out of scope for v1. Dual Agent Surfaces: Cad `:18775` / Scene `:18785` (same `Execute` catalogs as the UI).

## Consumers

- **CAD Studio** (`novolis-apps/src/CadStudio`) opens generated CAD documents for local design studies.
- **Novolis CAD Studio** (`novolis-apps/src/CadStudio`) — product shell: Draft 2D/3D + Model + Stage/Render + explicit Ship mode; Cad + Scene agent attach when enabled
- **Draft Studio** — Cad-only author of `.cadjson`; optional Export Phys for `.cadphys.json`
- **CalypsoCad** (dogfood) — consumes a selected Books vessel manifest; headless PNG / regenerate; manual exterior edits remain local studies
- DXF, STL, OBJ, and tessellated STEP convert through `.cadjson`. Analytic STEP B-rep stays out of scope until a kernel tessellates it.
- Future glTF converters — schemas keep layers, ACI-friendly `colorIndex`, NURBS, and mesh normals/UVs
- Future **`.archijson`** (deferred) — building semantics will reference layer catalogs and project into `.cadjson`

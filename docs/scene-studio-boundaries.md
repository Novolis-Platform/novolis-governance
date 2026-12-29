# Scene studio boundaries

Product contract for CAD Studio, Asset Studio, 4D Studio, and Ship. New mesh DCC, scene staging, and shader-graph work lands in the host that owns that document.

## Authorities

| Host | Owns | Document | Does not own |
| --- | --- | --- | --- |
| CAD Studio | Sketch, features, assemblies, isolate, drawings, cadspec, Draft 3D mesh preview | `.cadjson` | Shader graphs, look assignment, mesh DCC, scene timeline, vessel lock |
| Asset Studio | Material and coating recipes, layers, exposed parameters, look preview | `.novmaterial.json` | Scenes, CAD features, cameras, animation, asset assemblies |
| 4D Studio | Scene authoring: CAD links, native meshes, look instances, lights, cameras, later time | `.nov3djson` | B-rep history, shader compilation, ship lock |
| Ship | Vessel arrangement and lock | `.shipjson` | Generic CAD or DCC as the source of truth |

Ship stays on `.shipjson`. CAD Studio may still open Ship as an explicit projection. This contract does not split Ship Designer into its own app.

## Combination

The scene is the combination document. 4D Studio authors `.nov3djson` and combines:

- CAD tessellation linked from `.cadjson` through `Novolis.Cad.SceneBridge`
- Native meshes, generators, and modifiers from `Novolis.Modeling.Scene`
- Look instances: Visual recipe id plus exposed parameter overrides
- Lights, cameras, and later scene tracks

CAD Studio may keep a read-only or refreshable shaded publication preview of the current CAD document. Draft 3D and CAD stills are the mesh preview: they shade a simple mesh from the stock albedo already stored on each part. Shell plates, the inner mould, and visual finish stay in the tree and draw when isolated. Hull-hidden, isolate, and slice views stay on that same mesh preview. Decals, hull artwork, PBR, and other dressing belong in 4D Studio.

## Looks

Asset Studio is the shader and coating lab. A look is a parametric `MaterialGraph` / `VisualRecipe` that can represent any stock or coating: metal, paint, oak, glass, rubber, water, primer, clearcoat.

CAD Studio shows the assigned stock or coating name as read-only text. 4D Studio assigns recipe ids and overrides exposed parameters. CAD and 4D Studio do not grow a second shader editor. CAD `CadResolvedMaterial` remains a compact preview cache keyed by recipe id so Draft 3D can read stock albedo without opening Asset Studio. Shader graphs never live inside `.cadjson`.

## Handoffs

| Handoff | From | To | Rule |
| --- | --- | --- | --- |
| Tessellate / link | `.cadjson` | `.nov3djson` | SceneBridge stays one-way. Scene stores source path, content stamp, and entity ids. |
| Refresh CAD link | CAD Studio save | 4D Studio | Retessellate linked nodes. Keep scene placement, looks, lights, and native meshes. |
| Assign look | Asset Studio recipe | Scene mesh | Store recipe id plus instance overrides. Resolve at preview and render. |
| Edit look | 4D Attributes | Asset Studio | Override exposed parameters. Graph surgery opens Asset Studio. |
| Bake for export | Scene plus recipes | STL / glTF / stills | Lower looks through Visual adapters. Record exact versus baked. |
| Ship projection | `.shipjson` | CAD or scene | Explicit import. Ship lock remains authoritative. |

Scene mesh edits never rewrite fillets or hole diameters. CAD feature edits stay in CAD Studio.

## Shared

- Meters, +Y up, ground on XZ
- Studio chrome, Objects, Attributes, selection
- Look ids, coating names, instance overrides
- Agent Execute catalogs

## Keep

- `Novolis.Cad.SceneBridge` as the CAD-to-scene tessellation authority
- `Novolis.Modeling.Scene` as the renderer-neutral combination document
- `VisualRecipe` as the canonical look; stack, graph, and inspector stay projections of one recipe
- Shared studio chrome so the hosts still feel like one Novolis 3D family

## Related

- [library-boundaries.md](library-boundaries.md)
- [apps-repos.md](apps-repos.md)
- [cadjson.md](cadjson.md)

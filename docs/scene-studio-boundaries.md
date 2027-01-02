# Scene studio boundaries

Product contract for CAD Studio, Asset Studio, 4D Studio, and Ship. Model geometry stays in CAD Studio. 4D Studio expresses a scene via a stage; the scene is the still or video. Shader graphs land in Asset Studio.

## Authorities

| Host | Owns | Document | Does not own |
| --- | --- | --- | --- |
| CAD Studio | Sketch, features, assemblies, isolate, drawings, cadspec, Draft 3D mesh preview | `.cadjson` | Shader graphs, look assignment, mesh DCC, stage animation, vessel lock |
| Asset Studio | Material and coating recipes, layers, exposed parameters, look preview | `.novmaterial.json` | Stages, CAD features, cameras, animation, asset assemblies |
| 4D Studio | Express a scene via a stage: linked models, stage cameras, stage lights, environment, look instances, animation, shot list, render | `.stage.json` | B-rep history, mesh modelling, shader compilation, ship lock |
| Ship | Vessel arrangement and lock | `.shipjson` | Generic CAD or DCC as the source of truth |

Ship stays on `.shipjson`. CAD Studio may still open Ship as an explicit projection. This contract does not split Ship Designer into its own app.

## Combination

The stage is the combination document. 4D Studio authors `.stage.json` and combines:

- Linked `.cadjson` models tessellated through `Novolis.Cad.SceneBridge`, each keeping its own node identities on the stage
- Stage cameras (CAD cameras stay in the `.cadjson`)
- Stage lights, sun, ambient, and skybox
- Model fixture lamps that belong to the linked CAD
- Look instances: Visual recipe id plus exposed parameter overrides
- Animation: placement, paths, light intensity, and model state such as hatch open
- Scene program: camera cuts, multicam layouts, and cameras that keep moving on a path rail
- Path follow plus an optional bank rail, so a ship or camera can take jaunty angles
- Optional smooth spline interpolation rounds rail control-point corners into continuous travel
- Camera look-at of a moving model, so a rail camera can keep the ship in frame
- Stage particle emitters for engine burn and glow, parented to a model so they follow the shot. Attach engine burns uses nozzle exits, then aft RCS pods on craft that have no main engine.

The scene is the rendered still or video. The 4D viewport shows a 16:9 film gate that matches publication framing. Window dumps include that live viewport. Publication stills and video use persistent Cycles workers, loading every linked CAD state once and applying the stage transform, art atlas, model lamps, stage lamps, particles, environment, and skybox for each frame. A ship, a station, and a worker bee can therefore share one 4K frame without dropping their authored finish. Cycles is the authoritative master. 4D Studio also offers explicit Raylib GPU companion stills and MP4s; those rasterized takes keep the same staged CAD content where the GPU path supports it, and they never act as a Cycles fallback or automatic second write. Draft export is 1920×1080 and Final export is 3840×2160; Draft reduces resolution and samples only, never substitutes a viewport or GPU-preview render. Stage cameras store a vertical field of view; publication export converts that to the horizontal field used by the CAD renderer. One video render can jump from camera to camera, stack two or three cameras vertically, and switch to a 2×2 layout at four cameras. Multicam tiles keep the 16:9 camera frame and letterbox into the slot. A rail camera keeps its follow motion for the full stage duration while the cut looks elsewhere, including when the program starts and ends on that rail.

A new stage starts with a preview camera and empty Models, Cameras, Lights, and Paths lists. Link model adds a CAD document as one placed object. Sub-parts stay selectable and read-only. Hatch and lamp values are scene states on that instance, and the timeline can change them. The timeline shows camera cuts as colored Time Segments with cut lines, plus keyed tracks. Refresh models retessellates and keeps placement, looks, lights, animation, and instance state.

CAD Studio keeps Plan, Draft 3D, and Simulation for the open model. Draft 3D and CAD stills are the mesh preview: they shade a simple mesh from the stock albedo already stored on each part. Shell plates, the inner mould, and visual finish stay in the tree and draw when isolated. Hull-hidden, isolate, and slice views stay on that same mesh preview. Decals, hull artwork, PBR, dressing, staging, and shot rendering belong in 4D Studio.

`.nov3djson` remains the tessellated mesh-graph dump from CAD export. 4D Studio can open that dump and treat it as a stage.

## Looks

Asset Studio is the shader and coating lab. A look is a parametric `MaterialGraph` / `VisualRecipe` that can represent any stock or coating: metal, paint, oak, glass, rubber, water, primer, clearcoat.

CAD Studio shows the assigned stock or coating name as read-only text. 4D Studio assigns recipe ids and overrides exposed parameters. CAD and 4D Studio do not grow a second shader editor. CAD `CadResolvedMaterial` remains a compact preview cache keyed by recipe id so Draft 3D can read stock albedo without opening Asset Studio. Shader graphs never live inside `.cadjson`.

## Handoffs

| Handoff | From | To | Rule |
| --- | --- | --- | --- |
| Link model | `.cadjson` | `.stage.json` | SceneBridge stays one-way. The stage stores source path, content stamp, entity ids, placement, and instance state. CAD cameras are not imported. |
| Refresh models | CAD Studio save | 4D Studio | Retessellate linked models. Keep stage placement, looks, lights, cameras, and animation. |
| Model state | Stage animation | Linked model | Sub-parts stay selectable. Hatch open, slide, travel, and lamp intensity are scene instance overrides. The timeline can key those states. The `.cadjson` stays the authored model. |
| Assign look | Asset Studio recipe | Stage mesh | Store recipe id plus instance overrides. Resolve at preview and render. |
| Edit look | 4D Attributes | Asset Studio | Override exposed parameters. Graph surgery opens Asset Studio. |
| Bake for export | Stage plus recipes | STL / glTF / stills | Lower looks through Visual adapters. Record exact versus baked. |
| Ship projection | `.shipjson` | CAD or stage | Explicit import. Ship lock remains authoritative. |

Stage work never rewrites fillets or hole diameters. CAD feature edits stay in CAD Studio.

## Shared

- Meters, +Y up, ground on XZ
- Studio chrome, Objects, Attributes, selection
- Look ids, coating names, instance overrides
- Agent Execute catalogs

## Keep

- `Novolis.Cad.SceneBridge` as the CAD-to-mesh tessellation authority
- `Novolis.Modeling.Scene` as the renderer-neutral combination document
- `VisualRecipe` as the canonical look; stack, graph, and inspector stay projections of one recipe
- Shared studio chrome so the hosts still feel like one Novolis 3D family

## Related

- [library-boundaries.md](library-boundaries.md)
- [apps-repos.md](apps-repos.md)
- [cadjson.md](cadjson.md)

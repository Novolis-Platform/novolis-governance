# Cad atlas

`novolis.cad.atlas` is the drawing-set companion for a `.cadjson` document. File extension: `.cadatlas.json`. Schema: [`novolis.cad.atlas.schema.json`](../schemas/cad/novolis.cad.atlas.schema.json).

The atlas does not generate geometry. `.cadjson` stays the source of truth. `.cadspec` stays bounds and inventory. The atlas names which isolated subjects to draw, how to crop or band them, and that each pair is written as PNG and SVG.

## Load

1. Read `.cadatlas.json`.
2. Resolve `document` relative to the atlas file.
3. Optionally read `spec` for levels and stations.
4. Resolve each sheet against the live document: spaces, assemblies, named selections, classification, or the whole model.
5. Write one sheet and one ISO for every resolved subject.

Named working sets live on the cadjson as first-class `selections`: `{ [name]: uuid[] }`. Readers also accept the older `properties.selections` bag so existing documents keep loading.

## Sheet subjects

| `subject` | Isolates |
| --- | --- |
| `all` | Every drawable part, after omit and exclude filters |
| `space` | `CadClassification.ContentsOfSpace` for the named space |
| `assembly` | Members of `properties.semanticRegistry` |
| `selection` | The named cadjson selection |
| `entities` | Named or identified entities |
| `classification` | Layer, space, and tag filters |

`expand` may add sheets from every selection, every assembly, station plates, or declared bands. Recipes on a selection expander apply crop, pose, and passage rules when the selection matches.

## Outputs

Each sheet writes:

- `*-sheet.png` and `*-iso.png` — 1920 x 1280 visual plates
- `*-sheet.svg` and `*-iso.svg` — the same views as vector technical drawings, with entity ids on the geometry

The gallery index, HTML, and PDF sit beside those files. Hosts may add their own reference numbers and publication paths.

`shadeNoiseRgb` is optional. When a shaded ISO uses that RGB, the drawer applies deterministic cell noise so a flat finish can read as a patterned surface.

## Package

[`Novolis.Cad.Atlas`](https://github.com/Novolis-Platform/novolis-cad) loads the companion, resolves sheets, and writes the PNG and SVG pairs.

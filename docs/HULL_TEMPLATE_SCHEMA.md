# Volumetric Hull Template Schema

Schema version: **2**

The generator treats `data/hull_templates.json` as a closed schema. Unknown template, cross-section, deck, or outer-skin fields are rejected by `HullTemplateGenerator.validate_template_schema()` so the data file cannot silently accumulate fields that do not affect generated geometry.

## Retained fields

| Field | Generator use |
| --- | --- |
| `schema_version` | Validated by `load_templates()` against the generator's supported schema version. |
| `label` | Used as the default generated blueprint/design name when no explicit `name` option is supplied. |
| `shell_half_width` | Maximum half-beam before each station's `cross_sections.width_scale` is applied. |
| `shell_half_height` | Maximum half-height before each station's `cross_sections.height_scale` is applied. |
| `station_positions` | Station X coordinates, ordered stern-to-bow. At least three strictly increasing stations are required so the hull has multiple closed cross sections. |
| `cross_sections` | Per-station `width_scale` and `height_scale`; this is the single source of truth for bow and stern taper. |
| `frames` | Station indices whose perimeter ring uses the reinforced steel `i_beam` treatment instead of the lighter aluminum `cross_brace` ring. |
| `bulkheads` | Station indices that require a reinforced perimeter ring; combined with `frames` for ring selection. |
| `decks` | Interior deck X positions plus `height_fraction` and `width_fraction`, used to build deck beams, interior deck panels, and internal mounting hosts. |
| `outer_skin_bands.material` | Material assigned to all shell panels and longitudinal shell rails. |
| `outer_skin_bands.thickness` | Shell panel thickness, clamped to the generator's minimum panel thickness. |
| `engine_sites` | Ordered site IDs assigned to stock engine mounts on the stern through-hull surface. |
| `stock_loadout` | Ordered component IDs mounted when the caller does not provide a custom loadout. |

## Removed fields

| Removed field | Decision |
| --- | --- |
| `form` | Removed. It was descriptive only; `station_positions` plus `cross_sections` already define the actual hull form. |
| `top_lanes`, `side_rows` | Removed. The generator builds one full-span top, bottom, port, and starboard shell panel per station interval; these counts did not affect panel topology. |
| `outer_skin_bands.top_lanes`, `outer_skin_bands.side_rows` | Removed for the same reason: they duplicated the unused top-level lane/row counts. |
| `bow_taper`, `stern_taper` | Removed. Both duplicated a partial subset of `cross_sections`; keeping both invited contradictory geometry. |
| `stringers` | Removed. Shell-support and internal mounting rails are mandatory structural topology derived by the generator from the station graph, not per-template optional strings. |
| `mount_sites` | Removed. Surface sites are allocated from actual hull cross-section clearance and module footprints; predeclared row counts were not enforced and therefore were dead data. |

## Engine orientation

Through-hull engine sites keep their geometric outward surface normal (`-x` on the stern) so the nozzle protrudes outward. `ModuleMountSystem.resolve_modules()` derives the thrust reaction axis separately: for a `through_hull` engine site, thrust direction is the opposite of the outward normal, producing forward `+x` thrust in the hull frame. Legacy node-mounted engines have no through-hull exposure and continue to use their authored normal directly.

# Porting the Game Animation Sample to Godot

[DefaultLevel](../scenes/demos/default_level.tscn) loads the obstacle course and a playable character with GASP controls. The animation player uses the UEFN skeleton for the source clips. See the [controls](../README.md#controls) and the [verification report](verification.md) for a comparison with Unreal Engine.

## Obstacle course

Step onto the blue **01** pad to the left of the starting point. Move towards the orange wall and press Space just before reaching it. In open space, the character jumps normally. Holding Space repeats the obstacle check without triggering repeated jumps. Keep W and Shift held during a climb to resume sprinting. Press R to return to the start.

Follow the blue pads to run the routes in sequence or walk to a lane of your choice.

| Route | What to try |
| --- | --- |
| 01 Hurdle | Clear the narrow wall with one hand for support, or climb onto the wide block on the right. |
| 02 Climb | Pull yourself up a 2.5 m wall and vault over the railing above the drop. |
| 03 Combo | Chain low and high obstacles together. |
| 04 Vault | Cross the upper platforms, jump the gap and vault over the railing on the way down. |
| 05 Catch | Take a running jump from the edge. Hold Space until you catch the ledge, or press it again near the far edge while airborne. Try F8 and W at the first gap. The ledge on the left is lower. |
| 06 Drop | Jump off the circular platform from a height of 30.2 m. |
| 07 Slope | Descend a ramp whose gradient changes along the way. |

After catching a ledge, the character pulls up or moves over the edge. The current implementation does not support hanging in place or moving sideways along a ledge. Weapons stay holstered during traversal. The character draws the selected weapon again when the action ends.

The route geometry comes from DefaultLevel in Epic Games’ Game Animation Sample 5.7. Godot supplies the materials, labels and pad visuals. The port omits Unreal Editor widgets.

### Things to try

* **Ledge catches.** On route 05, jump across the gap. Hold Space or press it again near the far edge while airborne. Keep W and Shift held through the climb to resume sprinting.
* **Animation library.** Press F4 and search for `Relaxed`, `Vault` or `Sprint`. Select a clip, then press Space outside the search field to pause or resume. Drag the slider to inspect individual frames. Hold the right mouse button and drag to orbit, or scroll to zoom. Press F4 again to return.
* **NPC level.** Press F9, approach an empty bench seat and press E to sit. Press E again to stand up. F9 returns you to the course.

### Adding traversal to another scene

1. Give each obstacle its own static body and add it to the `traversable` group. Set the FullBody adapter’s `traversal_path` to the traversal bank.
2. The [ledge probe](../mechanics/character/ledge_probe.gd) checks the surface, available hand space, obstacle depth, support on the far side and clearance for the character capsule.
3. [Traversal](../mechanics/character/full_body/traversal.gd) selects a clip and aligns its root motion with the ledge. As in `AC_TraversalLogic.PerformTraversalAction`, the character temporarily ignores collisions with just the obstacle being traversed. The adapter restores collisions when the action ends or resets.
4. On a drop, floor contact ends the fall. Pose search starts a fresh trajectory prediction after traversal and keeps the outgoing pose for blending.

## Green slope

The 62 × 62 m landscape to the right of the starting area is centered at (52, 0, −8) in Godot. The [Unreal exporter](../dev/tools/export_landscape.py) samples the collision surface in DefaultLevel. The local height data (`dev/tools/parkour_height.json`) stores a 249 × 249 grid of millimeter values at 25 cm intervals. Godot supplies the green material and grid lines. The floor covers terrain below zero as it does in the source map.

The [landscape builder](../dev/tools/pack_landscape.gd) uses the same data for the visual mesh and the `HeightMapShape3D` collider. After updating the heights, run this command once from the project root.

```sh
godot --headless --script res://dev/tools/pack_landscape.gd
```

At runtime the project loads the packed `parkour_landscape.scn`.

## Tuning

**Weapons.** Jolt simulates each holstered weapon as a separate rigid body. The invisible `Sling` marker defines the pivot, with local +X pointing into the character. Adjust mass, dimensions, angular limits, frequency and damping in the [carbine](../scenes/demos/carbine.tres) and [pistol](../scenes/demos/sidearm.tres) resources. Set the angular limit to zero to disable the sling. The simulation pauses when the character holds the weapon. Weapons ignore collisions with walls and the character to keep movement and aiming responsive.

**Audio.** Select the scene root in the Inspector and adjust **Foley Volume Db** for footsteps, slides and jumps. The default is −8 dB. Lower values make these sounds quieter.

## Project structure

| Directory | Contents |
| --- | --- |
| [mechanics/character/full_body](../mechanics/character/full_body) | Movement models, pose search, blending, foot placement and traversal |
| [integrations](../integrations) | Input, camera, character models, equipment and audio |
| [scenes/demos](../scenes/demos) | Obstacle course, NPC level and animation viewer |
| [dev/tests](../dev/tests) | Automated checks and reference captures |
| [dev/tools](../dev/tools) | Offline export and packing tools |

See the [asset inventory](inventory.csv) for the mapping from Unreal packages to Godot resources.

## Runtime update order

The [level script](../scenes/demos/default_level.gd) reads commands. The [FullBody adapter](../integrations/full_body_lab.gd) combines input with contact data. Sitting and traversal take priority over regular movement. Switching controllers on the ground clears the predicted trajectory and preserves the current velocity.

1. [CMC](../mechanics/character/full_body/motor.gd) handles acceleration and braking. [Mover](../mechanics/character/full_body/mover.gd) keeps smoothed velocity and turning state for each character. Prediction uses a copy of that state.
2. The [controller](../mechanics/character/full_body/controller.gd) selects a clip group for the current state. [Pose search](../mechanics/character/full_body/search.gd) compares candidates against the trajectory and current pose. The [player](../mechanics/character/full_body/playback.gd) reads the selected clips’ bone tracks and blends their poses.
3. The [foot rig](../mechanics/character/full_body/foot_rig.gd) adjusts foot placement after blending. The [equipment adapter](../integrations/uefn_equipment.gd) uses the resulting transforms to position the hands and stock. The [camera](../integrations/gasp_camera.gd) and [audio](../integrations/gasp_foley.gd) run separately from contact detection.
4. In [NPCLevel](../scenes/demos/npc_level.gd), each character maintains its own state. The [bench interaction](../mechanics/character/full_body/bench_action.gd) uses the approach side, offset and completion markers from the exported data.

## Rebuilding the data

The Git checkout excludes [18 generated files](../dev/tools/local-data.txt). They contain the processed character models, motion, audio, benches, terrain and per-level data. Keep the original Unreal project and intermediate exports outside Git.

On Windows, start with [Install.cmd](../Install.cmd) and choose `GameAnimationSample.uproject` from the UE 5.7 sample. See the [setup guide](setup.md) for prerequisites and [restoring files from another Godot checkout](setup.md#restore-an-existing-installation).

### Manual conversion

Use these steps when working on individual exporters. Use a disposable project copy because the export scripts switch maps.

1. Enable `PythonScriptPlugin` in the Unreal project. Run [gasp_inventory.py](../dev/tools/gasp_inventory.py), then [gasp_sources.py](../dev/tools/gasp_sources.py). The scripts write the inventory, graph exports, scene descriptions and supporting data to `.godot/gasp_audit`. To recapture reference input, use `gasp_reference.py`, `gasp_strafe_reference.py` and `gasp_mover_reference.py` in [dev/tools](../dev/tools).
2. Set `GASP_ARCHIVE` to an absolute output directory outside Git. Run [archive_gasp.py](../dev/tools/archive_gasp.py) in Unreal to export the FBX clips, JSON curves and `manifest.csv`. Keep that variable set for the Godot and Python steps. Set `NATIVE_MOTION` to the absolute path of the Godot project’s `.godot/native` directory and run [native_source.py](../dev/tools/native_source.py) in Unreal to export the mannequin, textures and Pose Search groups. Use `gasp_course.py` and `export_traversal.py` to prepare course geometry and traversal markers.
3. From the project root, run Godot 4.8 with `--headless --script res://dev/tools/native_fbx.gd`. Then run `python dev/tools/native_features.py` with NumPy installed. Pack the main bank with `native_pack.gd`. Repeat the FBX and feature steps for traversal and interaction clips using `--traversal` and `--interactions`, respectively. Pass custom arguments to Godot after a separate `--` separator. Pack each set with `pack_traversal.gd` using the same flag.
4. Once all three catalogs exist, run `python dev/tools/index_library.py`. For the remaining clips, repeat `native_fbx.gd`, `native_features.py` and `pack_traversal.gd` with `--library`. Run `python dev/tools/audit_catalog.py` to refresh the inventory.
5. Use `pack_gasp_audio.gd`, `pack_gasp_visuals.gd` and `pack_bench.gd` to build additional resources from FBX and WAV files. Run `bake_benches.py` to generate occupied-seat bindings. The project keeps [reference fixtures](../dev/tests/fixtures) and a [test log](checks.txt).

Additional outputs are listed below. Run Python conversion scripts from the Godot project root unless the table specifies the Unreal editor.

| Local data | Generation step |
| --- | --- |
| Obstacle dimensions and pads | Run `gasp_course.py` in Unreal, then `python dev/tools/course_layout.py dev/tools/layout.json` |
| Traversal decisions | Run `python dev/tools/bake_traversal.py` after exporting traversal graphs and sampling the clips |
| Running lean | Run `godot --headless --script res://dev/tools/native_lean.gd` |
| Footstep and scuff events | Follow the [audio steps](../assets/audio/README.md) |
| Slope | Follow the [green slope instructions](#green-slope) |

Follow the [testing guide](testing.md) to check the assembled project. The tests do not cover a full rebuild of every bank from a clean archive.

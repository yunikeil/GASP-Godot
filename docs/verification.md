# Comparison with Game Animation Sample 5.7

This report describes the local port as of December 18, 2026. The reference captures came from a local installation of Epic Games’ sample. Godot checks ran at a fixed 60 Hz without capturing the mouse. The [log of 25 checks](checks.txt) contains the recorded results. To repeat the checks, run `pwsh -File dev/tools/verify.ps1` from the project root.

[View the half-speed comparisons](comparison.md) for sprinting, jumping and turning. The full suite also includes [diagonal sprint transitions](../dev/tests/gasp_diagonal_sprint_check.gd) in both directions.

## Short steps and camera turns

The [DefaultLevel test](../dev/tests/gasp_camera_steps_check.gd) sends 12 short forward inputs, first in run mode and then in walk mode. When the input ends after 2, 4, 8 or 12 ticks, the controller starts blending back to idle immediately. For longer inputs, it selects a support foot and searches the braking clip for a frame with a matching stopping distance.

The test turns the camera 90° in both directions from a standstill, both upright and crouching. The feet maintain their heading through the first 50°. Beyond that threshold, camera speed influences the turn clip selection. Running trials hold W without Shift and turn 90° and 175° to either side. They measure speed, toe height during braking and the exit heading. These are Godot behavior checks without a frame-by-frame Unreal comparison.

## Shoe scuffs

The [Unreal exporter](../dev/tools/export_gasp_scuffs.py) writes `Scuff_L` and `Scuff_R` markers to a local cue table (`assets/audio/gasp_scuffs.json`) with timestamps in seconds and a foot index (0 for left, 1 for right). Regular footsteps follow the contact curves. Entering a clip partway through skips earlier cues. Scuffs play only near the ground, last up to 0.22 seconds and fade out over the final 0.07 seconds. Slides have separate audio handling.

## Course and NPC lighting

The `LevelVisuals` component in Unreal 5.7’s DefaultLevel and NPCLevel provided the white light direction (−30° pitch, −50° yaw in Unreal and +50° yaw in Godot), the 10 m fog start distance and the fog colors for three presets. Pads 01–03 change the background, fog, floor and blocks. NPCLevel uses the gray preset without lane markings.

Brightness, fog distance and shadow softness were adjusted by comparing frames. Godot uses procedural sky lighting, SSAO and ACES with fixed exposure to approximate the Unreal scene’s sky cubemap, Lumen and virtual shadow maps.

## Measurements against Unreal captures

| Comparison | Result | Scope and limitations |
| --- | --- | --- |
| CMC on flat ground | Maximum position error of 0.000086 m and speed error of 0.0000066 m/s | One unobstructed route |
| CMC capsule position in the scene | Maximum X, Y and Z errors of 0.018, 0.602 and 0.437 mm, respectively | Replay of `cmc_57.txt` with identical inputs |
| Joint positions | Mean 3D error of 7.08 cm and 5.37 cm at the left and right toe bases, 1.77 cm at the pelvis and 2.07 cm at the head | Left foot error averaged 9.13 cm during the turn. Bone position differences do not measure foot sliding relative to the floor. |
| Strafing | Gait and direction matched in all 24 trials. Speed error at the comparison point was at most 0.0000056 m/s. | At the sampled frames, 14 of 24 start clips and 18 of 24 stop clips matched. The final eight trials included four crouch trials and four repeat runs. |
| Mover in a straight line | Over 611 samples and roughly 25.37 m, peak X error was 18.91 cm and root mean square error was 12.48 cm. | Isolated movement model. Unreal reported zero actor velocity, so the comparison used positions. Input onset was inferred from motion with a two-tick delay. |
| Hurdle, mantle and climb from a standstill | Durations in ticks, Unreal → Godot, were 85 → 85, 113 → 114 and 142 → 140. | No movement input held |
| The same three obstacles with movement held | 51 → 52, 87 → 88 and 103 → 104 ticks | Both engines selected the same clips. Hand contacts were not compared on every frame. |

Reference data and checks include the [CMC recording](../dev/tests/fixtures/cmc_57.txt), [directions](../dev/tests/fixtures/directions_57.json), [camera motion](../dev/tests/fixtures/orbit_57.txt), [Mover recording](../dev/tests/fixtures/mover_57.txt) and [six traversal cases](../dev/tests/gasp_transit_check.gd).

## Checks within Godot

* Scene switching and return paths, CMC and Mover switching, three character models, nine camera presets, weapon handling and audio events were checked. D3D12 frames were inspected for both levels and the library. A complete video comparison across engines is still pending.
* Traversal tests covered 15 pads, overhead clearance, climb exits, jumps and falls. Holding Space or pressing it again near a ledge triggered a catch. A single tap far from the ledge did not.
* In each of two sets of 96 sharp reversals, the character reached 2 m/s in the new direction within the test window in 90 trials. At that point, the largest difference between torso heading and requested heading was 72.76°. Maximum projected backwards travel was 9.0 cm. These Godot stress tests have no equivalent Unreal reference capture.
* In NPCLevel, five NPCs and the player filled six seats on three benches. NPC paths were not compared frame by frame with Unreal.
* Terrain checks covered 62,001 vertices, 271 collision surface contacts and player support at the 6.078 m summit.

## Asset coverage

The [inventory](inventory.csv) uses the Unreal Asset Registry for the two selected levels and shared content under `/Game`. Its 3,085 packages include 1,503 AnimSequence assets, 154 PoseSearchDatabase assets, 28 PoseSearchSchema assets, 17 AnimBlueprint assets, 12 ControlRigBlueprint assets and two maps. The exported actor lists contain 98 entries for DefaultLevel and 14 for NPCLevel after filtering. Unreal actor counts and Godot node counts differ.

| Inventory label | Count | Meaning |
| --- | ---: | --- |
| runtime bank | 883 | Unique clips in gameplay banks. Inclusion does not guarantee selection in every mode. |
| viewer only | 491 | Clips decoded in the F4 viewer and excluded from locomotion pose search |
| sound bank | 253 | Footwear sounds on concrete, re-encoded for Godot |
| adaptation | 35 | Maps, models, actions and components with a corresponding implementation. The `target` field identifies its entry point. |
| reference | 1,423 | Other packages without individual confirmation of a port. Some supply data for calculations. |

The F4 library can open all 1,374 UEFN clips. Of the 827 clips in `neutral.res`, 14 also appear in other banks. The catalog lists each name once. Another 129 AnimSequence assets use other skeletons and fall outside this catalog.

## Known differences

1. Godot implements its own candidate selection, pose scoring and blending. The port covers only part of the Chooser, Pose Search and Animation Blueprint graphs. In trial 0, Godot selected `Run_Start_F_Lfoot` and Unreal selected `Run_Start_F_Rfoot`. Trial 2 also differs in the right-step variant. To investigate, compare the input pose vector and each candidate’s cost on the same tick.
2. The capsule uses `CharacterBody3D`. Godot handles foot and hand adjustments. Full Control Rig simulation, deformation correction and some collision modes are missing. Both movement controllers share the animation layer. Mover prediction, airborne turns and slope behavior still need synchronized reference captures.
3. NPCs approach benches and take seats. The port omits the full StateTree, navigation and Smart Objects systems. Scene layouts and materials have been adapted for Godot.
4. Other gaps include full Twin Stick support, mobile controls, network simulation, the MetaHuman set, Echo, TwinBlast, some debug cameras, editor widgets and the full MetaSounds mix. Weapons are a separate addition and are excluded from the Unreal comparison.

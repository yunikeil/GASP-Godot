# GASP Godot

Motion matching, traversal and third-person movement in **Godot 4.8**, compared with Epic Games’ [Game Animation Sample for Unreal Engine 5.7](https://www.fab.com/listings/880e319a-a59e-4ed2-b268-b32dac7fa016).

![Sprint, running hurdle and 180° turn at normal speed in Unreal Engine and Godot](docs/media/demo.gif)

<details>
<summary>Show all seven slow-motion comparisons</summary>

Both engines receive the same timed movement commands at 60 Hz. Each engine chooses its own animation. Watch which foot takes the landing and how the character turns when input reverses. [Capture notes](docs/comparison.md)

**Sprint and stop · 0.5×**

![Sprint and braking in Unreal Engine and Godot](docs/media/sprint.gif)

**Running jump · 0.5×**

![Running jump and landing in Unreal Engine and Godot](docs/media/jump.gif)

**180° turn · 0.5×**

![Direction reversal in Unreal Engine and Godot](docs/media/pivot.gif)

**Climb from standing · 2.5 m wall · 0.5×**

![Climbing onto a high wall from a standstill in Unreal Engine and Godot](docs/media/climb.gif)

**Running hurdle · 1 m barrier · 0.5×**

![Clearing a low barrier on the run in Unreal Engine and Godot](docs/media/hurdle.gif)

**Vault · 2.5 m drop · 0.5×**

![Vaulting over a railing and landing on the lower floor in Unreal Engine and Godot](docs/media/vault.gif)

**High fall · 30.2 m platform · 0.5×**

![Running off the high platform and landing in Unreal Engine and Godot](docs/media/drop.gif)

</details>

## Features

- Switch between Character Movement Component (CMC) and Mover on the same course.
- Vault walls, climb platforms and catch ledges across seven routes.
- Inspect individual clips in the animation viewer or try seated interactions in the NPC level.

[![Seven-route obstacle course](docs/preview.jpg)](docs/gasp-port.md#obstacle-course)

[Starting area](docs/start.jpg) · [Green slope](docs/slope.jpg)

## Getting started

**Windows setup** requires Unreal Engine 5.7, Godot 4.8, Python 3.10+ with pip and 12 GiB free on the temporary drive.

1. Download [Game Animation Sample](https://www.fab.com/listings/880e319a-a59e-4ed2-b268-b32dac7fa016) in the Epic Games Launcher and create a local project for UE 5.7.
2. Close the Godot project. Double-click [Install.cmd](Install.cmd) and select `GameAnimationSample.uproject`. The installer converts 1,374 animation clips and builds the models, levels and sounds. All 18 generated files stay local.
3. Launch [Run.cmd](Run.cmd), or open [project.godot](project.godot) in Godot and press **F5**. On later runs, go straight to this step.
4. Step onto the blue **01** pad to your left. Run towards the orange wall and press **Space** just before you reach it.

See the [setup guide](docs/setup.md) for custom editor paths, log files and restoring an existing installation.

## Controls

Movement, weapons and camera controls appear at the bottom left. Character selection, movement mode, debug tools, scene shortcuts and window controls appear at the bottom right.

| Input | Action |
| --- | --- |
| WASD / arrow keys | Move relative to the camera / world axes |
| Ctrl or F8 | Toggle walking and running |
| Hold Shift | Sprint |
| C | Crouch or slide at speed |
| Space | Jump in the open or traverse a nearby obstacle |
| Hold Space | Keep checking for a ledge while airborne |
| Middle mouse button | Toggle strafing while facing the camera’s heading |
| Right mouse button / left mouse button | Aim / fire while aiming |
| 1 / 2 / H | Draw the carbine / draw the pistol / holster |
| M | Cycle through UEFN, Manny and Quinn |
| F5 / V | Cycle camera presets / switch shoulders |
| N | Switch between CMC and Mover while grounded |
| F7 / P | Show the current clip / toggle the predicted path |
| R / J | Return to the start / teleport to the aim point if there is room |
| F4 / F9 | Open the animation library / visit the NPC level |
| E | Sit down or stand up in the NPC level |
| Esc / left mouse button | Release / recapture the cursor |
| F1 / F11 | Return to the course / toggle fullscreen |

[Course guide](docs/gasp-port.md#obstacle-course) · [Implementation](docs/gasp-port.md) · [Testing](docs/testing.md) · [Results and limitations](docs/verification.md)

## Credits

Based on Epic Games’ [Game Animation Sample](https://www.fab.com/listings/880e319a-a59e-4ed2-b268-b32dac7fa016). See [third-party notices](NOTICE.md) for the sample, comparison footage and PT Sans.

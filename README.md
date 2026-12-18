# Godot Motion Matching

A third-person character controller written in GDScript for Godot 4.8. It adapts motion matching and parkour traversal from Epic Games’ [Game Animation Sample (GASP)](https://www.fab.com/listings/880e319a-a59e-4ed2-b268-b32dac7fa016) for Unreal Engine 5.7.

[Download the demo for Windows or Linux](https://github.com/yunikeil/Godot-Motion-Matching-GASP/releases/latest) · [Build from source](#build-from-source) · [Controls](#controls)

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

## Try the demo

Download one executable for your platform. It includes the game data. On Linux, run `chmod +x GASP-Godot.x86_64` before the first launch.

Step onto the blue **01** pad to your left. Hold **W + Shift** and press **Space** just before the orange barrier. Press **P** to see the predicted path and **F7** to watch the selected animation change as you turn.

- Switch between Character Movement Component (CMC) and Mover on the same course.
- Vault walls, climb platforms and catch ledges across seven routes.
- Browse 1,374 clips in the animation viewer or try seated interactions in the NPC level.

[![Seven-route obstacle course](docs/preview.jpg)](docs/gasp-port.md#obstacle-course)

[Starting area](docs/start.jpg) · [Green slope](docs/slope.jpg)

## How motion matching works

The [controller](mechanics/character/full_body/controller.gd) selects a group of clips for the current movement. [Pose search](mechanics/character/full_body/search.gd) scores candidates against the current pose and predicted path. The [animation player](mechanics/character/full_body/playback.gd) blends into the selected clip. During a vault or climb, [traversal](mechanics/character/full_body/traversal.gd) aligns the clip’s root motion with the ledge.

## Build from source

**Windows setup** requires Unreal Engine 5.7, Godot 4.8, Python 3.10+ with pip and 12 GiB free on the temporary drive.

1. Download [Game Animation Sample](https://www.fab.com/listings/880e319a-a59e-4ed2-b268-b32dac7fa016) in the Epic Games Launcher and create a local project for UE 5.7.
2. Close the Godot project. Double-click [Install.cmd](Install.cmd) and select `GameAnimationSample.uproject`. The installer converts 1,374 animation clips and builds the models, levels and sounds. All 18 generated files stay local.
3. Launch [Run.cmd](Run.cmd), or open [project.godot](project.godot) in Godot and press **F5**. On later runs, go straight to this step.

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

## License

The project's original source code is available under the [MIT License](LICENSE). See [third-party notices](NOTICE.md) for Epic Games content, media and fonts.

# Movement comparison

Both sides run the CMC controller in DefaultLevel. The left panel is Play In Editor in Unreal Engine 5.7. The right panel is the Godot 4.8 port. Each engine picks its own poses. The gray and orange characters have different materials, and the Godot character carries equipment.

## Acceleration and braking

![Run, sprint and brake in Unreal and Godot at half speed](media/sprint.gif)

The character starts running on tick 0. Sprint starts on tick 48, ends on tick 120 and forward input stops on tick 135. The panels show ticks 30 through 170.

## Running jump

![Takeoff and landing in both engines at half speed](media/jump.gif)

Jump is pressed on tick 62 while running forward. The horizontal input stays held through landing. The panels show ticks 32 through 148. Both controllers detect ground contact on tick 124. Watch the right foot touch down while the left leg stays forward, then the left foot takes the next step. The [running jump test](../dev/tests/gasp_jump_turn_check.gd) checks foot order, floor clearance and travel during this transfer.

## Reversal

![Running reversal in both engines at half speed](media/pivot.gif)

On tick 81 the input reverses from forward to backward in world space. The panels show ticks 46 through 140. Unreal and Godot take opposite sides through this pivot. Neither recording was mirrored.

## Climbing and vaulting

![Standing climb in Unreal and Godot at half speed](media/climb.gif)

The character starts 68 cm from the 2.5 m wall. The traversal command comes on tick 0. Both engines start the climb on tick 1. Watch the hands on the edge as the feet come up.

![Running hurdle in Unreal and Godot at half speed](media/hurdle.gif)

The runner starts 4.5 m from a 1 m barrier. Both engines receive the traversal command on tick 47 and start the hurdle on tick 48.

![Running vault off an elevated platform in Unreal and Godot at half speed](media/vault.gif)

The approach and input timing match the hurdle. This time the railing stands at the edge of a 2.5 m platform. Watch how the feet clear the rail and reach the floor below.

## High fall

![Full descent from the 30.2 m platform in Unreal and Godot at half speed](media/drop.gif)

The character runs off the circular platform without pressing jump. Both engines select a step off the edge on tick 42. The clip covers ticks 18 through 212, including the full descent and the start of recovery. Godot begins braking sooner after impact, while Unreal stays low for longer. The camera follows the fall. The ramp passing behind the character belongs to the adjacent lane.

## Capture method

The simulation runs at 60 Hz with camera-facing strafing disabled. The ground clips use a side camera at a fixed height. The running jump uses a wider view. The camera follows elevation during the vault and high fall. Each clip uses every second simulation tick. The seven detailed comparisons play at 15 fps for **0.5×** speed. The [README demo](../README.md) plays excerpts from the sprint, hurdle and reversal at 30 fps for normal speed. Neither version interpolates frames. Each pair uses a shared input timeline, without shifting clips to match foot contacts.

For numerical comparisons and known differences see [verification](verification.md). The clips show individual runs, not a proof of animation parity.

Source footage uses Epic Games’ [Game Animation Sample](https://www.fab.com/listings/880e319a-a59e-4ed2-b268-b32dac7fa016).

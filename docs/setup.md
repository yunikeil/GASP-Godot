# Install the sample data on Windows

Use a trusted local copy of Epic’s [Game Animation Sample](https://www.fab.com/listings/880e319a-a59e-4ed2-b268-b32dac7fa016) for **Unreal Engine 5.7**. The exporter expects this sample’s asset layout and 1,374 animation sequences.

1. Install Unreal Engine 5.7, Godot 4.8 and Python 3.10+ with pip. Leave at least 12 GiB free on the temporary drive. If Python cannot import NumPy, setup downloads a binary wheel from the configured pip index into its temporary folder.
2. Close the Godot project. Double-click [Install.cmd](../Install.cmd) and choose `GameAnimationSample.uproject`. You can also drag the file or its enclosing folder onto the launcher.
3. Wait for the success message, then open [project.godot](../project.godot) in Godot and press **F5**, or use [Run.cmd](../Run.cmd).

The installer works on a temporary copy of the Unreal project. It enables the Python plugin there, exports animations and curves, builds the four Godot motion banks, and prepares models, levels and sounds. It checks all 1,374 clips and starts the course without a game window. Only missing files from the 18 entries in the [local data manifest](../dev/tools/local-data.txt) are installed. Existing data stays in place. Use a fresh checkout for a full rebuild.

## Custom paths

Setup looks for the default Epic Games and Steam installations, then searches PATH. In PowerShell, run the following from the Godot project root with your own paths.

```powershell
$env:GASP_PYTHON = 'D:\Python\python.exe'
$env:GASP_EDITOR = 'D:\Epic Games\UE_5.7\Engine\Binaries\Win64\UnrealEditor-Cmd.exe'
$env:GODOT = 'D:\Godot\godot.exe'
.\Install.cmd 'D:\Unreal Projects\GameAnimationSample\GameAnimationSample.uproject'
```

For unattended use, run `python dev/tools/setup_gasp.py "D:\Unreal Projects\GameAnimationSample"`. The same editor and Godot overrides apply. The selected Python interpreter runs the conversion.

## Restore an existing installation

If you have a working copy of GASP Godot, copy the generated files from that project instead of exporting the sample again. From the new checkout, run

```powershell
python dev/tools/local_data.py --from-dir "D:\Projects\GASP-Godot-working"
python dev/tools/local_data.py
```

This helper reads the Godot project root and skips files that already exist. For an Unreal project, use [Install.cmd](../Install.cmd).

## Troubleshooting

- If the editor cannot export the sample, check `.godot/setup/unreal.log`. If a packing step fails, check `.godot/setup/build.log`.
- If a complete set already exists, setup exits without rebuilding it. Use [the tests](testing.md) to check an existing installation.
- See the [manual conversion steps](gasp-port.md#rebuilding-the-data) for individual exporters and intermediate formats.

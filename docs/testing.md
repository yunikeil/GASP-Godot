# Testing GASP Godot

Run these commands from the repository root with Godot 4.8 and PowerShell 7. The checks run without a game window or mouse capture. Logs are written to `.godot/verification/`.

## Without local assets

The CMC, Mover and animation play-rate checks use the numerical reference data included in Git.

```powershell
pwsh -File dev/tools/verify.ps1 -SourceOnly
```

The runner defaults to the Windows Steam installation. For another installation, append `-Godot "/path/to/godot"`. You can also run one check directly.

```sh
godot --headless --path . --script res://dev/tests/gasp_motor_parity_check.gd -- --no-mouse-capture
```

## With local assets

[Install the sample data](setup.md) first. During conversion, the installer checks the animation library and starts the course headlessly. To check all 18 local files and run the full test suite, use the first two commands below. Use `-Filter` with a regular expression to select individual tests.

```powershell
python dev/tools/local_data.py
pwsh -File dev/tools/verify.ps1
pwsh -File dev/tools/verify.ps1 -Filter 'gasp_station|gasp_library'
```

See the [verification report](verification.md) for measurements and known limitations.

## Repository checks

Run `python dev/tools/check_repository.py` with Python 3.10 or later to check the Git index for broken documentation links, Python syntax errors, files above 5 MB and accidentally staged runtime data. The [GitHub workflow](../.github/workflows/repository.yml) runs the same check on pushes and pull requests.

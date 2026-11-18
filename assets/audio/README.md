# Local movement audio

The [Windows installer](../../docs/setup.md) builds the audio files automatically.

To rebuild just the audio, run [export_gasp_scuffs.py](../../dev/tools/export_gasp_scuffs.py) inside your working copy of the Unreal sample to create `gasp_scuffs.json`. Build `gasp_foley.res` from your exported WAVs with [pack_gasp_audio.gd](../../dev/tools/pack_gasp_audio.gd). Both files stay local. See the [data preparation guide](../../docs/gasp-port.md#rebuilding-the-data).

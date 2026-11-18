extends SceneTree

const PREFIX := "Foley_fs_1p_sneaker_concrete_"
const OUTPUT := "res://assets/audio/gasp_foley.res"
const SAMPLE_COUNTS := {
	"jump": 17, "land": 20, "run": 29, "runBackwds": 29, "scuff": 23,
	"scuffPivot": 15, "scuffWall": 26, "slideLong": 3, "slideShort": 4,
	"strafe": 29, "walk": 30, "walkBackwds": 28,
}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var folder := args[0] if not args.is_empty() else "res://.godot/gasp_audit"
	var files := DirAccess.get_files_at(folder)
	var bank := Resource.new()
	for category in SAMPLE_COUNTS:
		var randomizer := AudioStreamRandomizer.new()
		randomizer.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
		randomizer.random_pitch = 1.035
		for file in files:
			if not file.begins_with(PREFIX + category + "_") or not file.ends_with(".wav"):
				continue
			var source := AudioStreamWAV.load_from_file(folder.path_join(file), {"compress/mode": 2})
			if not source or source.format != AudioStreamWAV.FORMAT_QOA or source.get_length() <= 0.:
				push_error("Cannot encode GASP source WAV " + file)
				quit(1)
				return
			source.resource_name = file.get_basename()
			randomizer.add_stream(-1, source)
		if randomizer.streams_count != SAMPLE_COUNTS[category]:
			push_error("Incomplete GASP Foley category " + category)
			quit(1)
			return
		bank.set_meta(category, randomizer)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var result := ResourceSaver.save(bank, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	print("Packed 253 GASP 5.7 concrete sneaker recordings into 12 categories")
	quit(result)

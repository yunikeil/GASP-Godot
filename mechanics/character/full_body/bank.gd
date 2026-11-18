extends Resource

# Shared, read-only after import. Decode only the current sequence per actor.
@export var bones: PackedStringArray
@export var groups: Dictionary
@export var chunks: Array[Resource]
@export var features: Dictionary
const WIDTH := 18
const FPS := 30.
const CHANNELS := 7

func count(key: String) -> int:
	var rows: PackedVector3Array = features[key]
	return rows.size()/WIDTH

func unpack(key: String) -> PackedFloat32Array:
	var compressed: PackedByteArray
	for chunk in chunks:
		if chunk.data.has(key):
			compressed = chunk.data[key]
			break
	return compressed.decompress(count(key)*bones.size()*CHANNELS*4, FileAccess.COMPRESSION_ZSTD).to_float32_array()

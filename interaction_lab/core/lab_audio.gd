class_name InteractionLabAudio
extends Node3D

const SAMPLE_RATE: int = 22050

var _players: Array[AudioStreamPlayer3D] = []
var _streams: Dictionary = {}


func _ready() -> void:
	_streams[&"touch"] = _make_tone(440.0, 0.045, 0.12)
	_streams[&"progress"] = _make_tone(620.0, 0.06, 0.10)
	_streams[&"mistake"] = _make_tone(155.0, 0.13, 0.16)
	_streams[&"success"] = _make_chime()
	for index: int in range(4):
		var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		player.name = "Voice%d" % index
		player.max_distance = 14.0
		player.unit_size = 4.0
		add_child(player)
		_players.append(player)


func play_cue(cue: StringName, world_position: Vector3 = Vector3.ZERO) -> void:
	if not _streams.has(cue):
		return
	for player: AudioStreamPlayer3D in _players:
		if player.playing:
			continue
		player.position = to_local(world_position)
		player.stream = _streams[cue] as AudioStream
		player.play()
		return


func _make_tone(frequency: float, duration: float, volume: float) -> AudioStreamWAV:
	var sample_count: int = maxi(1, int(duration * float(SAMPLE_RATE)))
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(sample_count * 2)
	for sample_index: int in range(sample_count):
		var envelope: float = 1.0 - (float(sample_index) / float(sample_count))
		var wave: float = sin(TAU * frequency * float(sample_index) / float(SAMPLE_RATE))
		var value: int = int(clampf(wave * envelope * volume, -1.0, 1.0) * 32767.0)
		bytes.encode_s16(sample_index * 2, value)
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	return stream

func _make_chime() -> AudioStreamWAV:
	var duration: float = 0.32
	var sample_count: int = int(duration * float(SAMPLE_RATE))
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(sample_count * 2)
	for sample_index: int in range(sample_count):
		var time: float = float(sample_index) / float(SAMPLE_RATE)
		var envelope: float = exp(-7.5 * time)
		var wave: float = (
			sin(TAU * 523.25 * time)
			+ 0.55 * sin(TAU * 659.25 * time)
			+ 0.35 * sin(TAU * 783.99 * time)
		) / 1.9
		var value: int = int(clampf(wave * envelope * 0.16, -1.0, 1.0) * 32767.0)
		bytes.encode_s16(sample_index * 2, value)
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	return stream

extends RefCounted
## Reading and writing sound files and projects.

const Cfg = preload("res://core/config.gd")


## The 44-byte header at the start of every WAV file.
static func wav_header(channels: int, sample_rate: int, bits: int, data_bytes: int, is_float: bool) -> PackedByteArray:
	var h := PackedByteArray()
	h.resize(44)
	@warning_ignore("integer_division")
	var block := channels * bits / 8
	h.encode_u32(0, 0x46464952)  # "RIFF"
	h.encode_u32(4, 36 + data_bytes)
	h.encode_u32(8, 0x45564157)  # "WAVE"
	h.encode_u32(12, 0x20746d66)  # "fmt "
	h.encode_u32(16, 16)
	h.encode_u16(20, 3 if is_float else 1)
	h.encode_u16(22, channels)
	h.encode_u32(24, sample_rate)
	h.encode_u32(28, sample_rate * block)
	h.encode_u16(32, block)
	h.encode_u16(34, bits)
	h.encode_u32(36, 0x61746164)  # "data"
	h.encode_u32(40, data_bytes)
	return h


## Mono 32-bit float WAV. Instant to write, and opens in any audio editor.
static func write_float_mono(path: String, data: PackedFloat32Array) -> int:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(wav_from_floats(data))
	f.close()
	return OK


static func wav_from_floats(data: PackedFloat32Array) -> PackedByteArray:
	var bytes := data.to_byte_array()
	var out := wav_header(1, Cfg.SR, 32, bytes.size(), true)
	out.append_array(bytes)
	return out


static func read_float_mono(path: String) -> PackedFloat32Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return PackedFloat32Array()
	var bytes := f.get_buffer(f.get_length())
	f.close()
	return floats_from_wav(bytes)


## The same for a file that is already in memory.
static func floats_from_wav(bytes: PackedByteArray) -> PackedFloat32Array:
	# only our own kind of file: mono, 32-bit float, our sample rate, plain header
	if bytes.size() < 48 or bytes.decode_u16(20) != 3 or bytes.decode_u16(34) != 32:
		return PackedFloat32Array()
	if bytes.decode_u16(22) != 1 or bytes.decode_u32(24) != Cfg.SR or bytes.decode_u32(36) != 0x61746164:
		return PackedFloat32Array()
	var body := bytes.slice(44)
	body.resize(body.size() - body.size() % 4)
	return body.to_float32_array()


## 16-bit stereo WAV from interleaved little-endian sample bytes.
static func write_pcm16_stereo(path: String, pcm: PackedByteArray) -> int:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(wav_header(2, Cfg.SR, 16, pcm.size(), false))
	f.store_buffer(pcm)
	f.close()
	return OK


static func wav_from_pcm16_stereo(pcm: PackedByteArray) -> PackedByteArray:
	var out := wav_header(2, Cfg.SR, 16, pcm.size(), false)
	out.append_array(pcm)
	return out


## Load any ordinary WAV file as mono floats at the instrument's sample rate.
static func load_wav_mono(path: String, max_seconds: float = 20.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if not FileAccess.file_exists(path):
		return out
	var floats := read_float_mono(path)
	var src_rate := float(Cfg.SR)
	if floats.is_empty():
		var wav := AudioStreamWAV.load_from_file(path, {"compress/mode": 0, "force/mono": true})
		if wav == null or wav.format != AudioStreamWAV.FORMAT_16_BITS:
			return out
		var data := wav.data
		var step := 4 if wav.stereo else 2
		@warning_ignore("integer_division")
		var count := data.size() / step
		floats.resize(count)
		for i in count:
			floats[i] = data.decode_s16(i * step) / 32768.0
		src_rate = float(wav.mix_rate)
	var limit := int(max_seconds * src_rate)
	if floats.size() > limit:
		floats.resize(limit)
	if absf(src_rate - Cfg.SR) < 1.0:
		return floats
	# different sample rate: stretch it to ours with straight-line interpolation
	var ratio := src_rate / Cfg.SR
	var n := int(floats.size() / ratio)
	out.resize(n)
	floats.append(0.0)
	for i in n:
		var p := i * ratio
		var i0 := int(p)
		out[i] = floats[i0] + (floats[i0 + 1] - floats[i0]) * (p - i0)
	return out


static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		push_warning("%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data


static func write_json(path: String, data: Variant) -> int:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return OK


static func write_text(path: String, text: String) -> int:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK


static func list_files(dir_path: String, ext: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	for name in d.get_files():
		if name.to_lower().ends_with(ext):
			out.append(name)
	out.sort()
	return out


static func safe_name(text: String) -> String:
	var out := ""
	for ch in text.strip_edges():
		if ch.is_valid_identifier() or ch.is_valid_int() or ch == "-" or ch == " ":
			out += ch
	out = out.strip_edges().replace(" ", "-").to_lower()
	return out if out != "" else "untitled"

extends RefCounted
## Just enough of the zip format to pack a project into one file and unpack it
## again. The files are ordinary zips: any computer can open them.
##
## Godot can already squeeze bytes into the gzip format, which is the same
## squeezed data a zip holds with a different wrapper around it, so all that is
## left to do is change the wrapper.

const LIMIT := 400 * 1024 * 1024        # refuse to unpack more than this


## Write a zip. `entries` is name -> PackedByteArray.
static func write(path: String, entries: Dictionary, tick: Callable = Callable()) -> int:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	var directory := PackedByteArray()
	var count := 0
	for name: String in entries:
		var raw: PackedByteArray = entries[name]
		var label := name.to_utf8_buffer()
		var method := 0
		var body := raw
		var crc := 0
		if raw.size() > 0:
			var gz := raw.compress(FileAccess.COMPRESSION_GZIP)
			# 10 bytes of header in front, checksum and length (8 bytes) behind
			crc = gz.decode_u32(gz.size() - 8)
			if gz.size() - 18 < raw.size():
				method = 8
				body = gz.slice(10, gz.size() - 8)
		var head := PackedByteArray()
		head.resize(26)
		head.encode_u16(0, 20)                   # needs zip 2.0
		head.encode_u16(2, 0x0800)               # names are UTF-8
		head.encode_u16(4, method)
		head.encode_u16(6, 0)                    # time
		head.encode_u16(8, 0x5B21)               # date: 2025-09-01, never wrong enough to matter
		head.encode_u32(10, crc)
		head.encode_u32(14, body.size())
		head.encode_u32(18, raw.size())
		head.encode_u16(22, label.size())
		head.encode_u16(24, 0)
		var at := f.get_position()
		f.store_32(0x04034b50)
		f.store_buffer(head)
		f.store_buffer(label)
		f.store_buffer(body)
		var entry := PackedByteArray()
		entry.resize(46)
		entry.encode_u32(0, 0x02014b50)
		entry.encode_u16(4, 20)
		for i in 26:
			entry[6 + i] = head[i]
		entry.encode_u32(42, at)
		directory.append_array(entry)
		directory.append_array(label)
		count += 1
		if tick.is_valid():
			await tick.call(count / float(entries.size()))
	var start := f.get_position()
	f.store_buffer(directory)
	var tail := PackedByteArray()
	tail.resize(22)
	tail.encode_u32(0, 0x06054b50)
	tail.encode_u16(8, count)
	tail.encode_u16(10, count)
	tail.encode_u32(12, directory.size())
	tail.encode_u32(16, start)
	f.store_buffer(tail)
	var err := f.get_error()
	f.close()
	return err


## Read the named files out of a zip: name -> PackedByteArray. Anything else in
## it is left alone. An empty result means it was not a zip we can read.
static func read(path: String, wanted: PackedStringArray) -> Dictionary:
	var out := {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 22:
		return out
	var z := f.get_buffer(f.get_length())
	f.close()
	# the directory's address is in a record at the very end
	var end := z.size() - 22
	var floor_at := maxi(end - 65535, 0)
	while end >= floor_at and z.decode_u32(end) != 0x06054b50:
		end -= 1
	if end < floor_at:
		return out
	var count := z.decode_u16(end + 10)
	var at := z.decode_u32(end + 16)
	var total := 0
	for i in count:
		if at + 46 > z.size() or z.decode_u32(at) != 0x02014b50:
			return out
		var method := z.decode_u16(at + 10)
		var crc := z.decode_u32(at + 16)
		var packed := z.decode_u32(at + 20)
		var full := z.decode_u32(at + 24)
		var name_len := z.decode_u16(at + 28)
		var extra := z.decode_u16(at + 30)
		var note := z.decode_u16(at + 32)
		var local := z.decode_u32(at + 42)
		var name := z.slice(at + 46, at + 46 + name_len).get_string_from_utf8().get_file()
		at += 46 + name_len + extra + note
		if not wanted.has(name):
			continue
		total += full
		if total > LIMIT or local + 30 > z.size() or z.decode_u32(local) != 0x04034b50:
			return out
		var body_at := local + 30 + z.decode_u16(local + 26) + z.decode_u16(local + 28)
		if body_at + packed > z.size():
			return out
		var body := z.slice(body_at, body_at + packed)
		if method == 0:
			out[name] = body
		elif method == 8 and full > 0:
			var gz := PackedByteArray([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3])
			gz.append_array(body)
			var tail := PackedByteArray()
			tail.resize(8)
			tail.encode_u32(0, crc)
			tail.encode_u32(4, full)
			gz.append_array(tail)
			var raw := gz.decompress(full, FileAccess.COMPRESSION_GZIP)
			if raw.size() == full:
				out[name] = raw
		else:
			out[name] = PackedByteArray()
	return out

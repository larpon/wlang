$import io
$import mem

struct Reader {
	n int
}

struct ReaderRef {
	src &io.Reader
}

fn (h &ReaderRef) first_byte() !u8 {
	b := []u8{len: 1}
	h.src.read_at(u64(0), b.data, 1)!
	return b[0]
}

fn test_use_imported_struct_method_in_file_with_same_named_types() {
	data := [u8(7), 8, 9]
	src := io.new_reader_from_bytes(data, mem.Allocator{}) or { panic(err.msg()) }
	defer {
		src.free()
	}
	h := &ReaderRef{
		src: src
	}
	println(h.first_byte() or { panic(err.msg()) })
}

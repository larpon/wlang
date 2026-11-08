$import net.http

fn scan_all(cs &http.ChunkedScanner, text string, step int) int {
	cs.reset()
	used := 0
	for used < int(text.len) && !cs.is_done() && !cs.has_failed() {
		piece :: if int(text.len) - used < step { int(text.len) - used } else { step }
		got :: cs.feed(text.str + used, piece)
		used = used + got
		if got < piece {
			break
		}
	}
	return used
}

fn test_simple_body_ends_after_last_chunk() {
	cs := http.ChunkedScanner{}
	body :: '5\r\nhello\r\n0\r\n\r\n'
	for step in [1, 2, 3, 7, 100] {
		assert scan_all(&cs, body, step) == int(body.len)
		assert cs.is_done()
	}
}

fn test_data_ending_like_last_chunk_is_not_the_end() {
	cs := http.ChunkedScanner{}

	partial :: '7\r\nab0\r\n\r\n'
	assert scan_all(&cs, partial, 4) == int(partial.len)
	assert !cs.is_done()
	assert !cs.has_failed()
}

fn test_trailers_and_extensions() {
	cs := http.ChunkedScanner{}
	body :: '4;name=value\r\nwiki\r\nA\r\n0123456789\r\n0\r\nExpires: never\r\nX-Sum: 1\r\n\r\n'
	assert scan_all(&cs, '${body}HTTP/1.1 200 OK'@temp, 5) == int(body.len)
	assert cs.is_done()

	cut :: '0\r\nExpires: never\r\n'
	assert scan_all(&cs, cut, 1) == int(cut.len)
	assert !cs.is_done()
}

fn test_malformed_bodies_fail() {
	cs := http.ChunkedScanner{}
	for bad in ['x\r\n', '5\r\nhelloX\r\n', '5\nhello', '\r\n', 'FFFFFFFFFFFFFFFF\r\n', '0\r\n\n'] {
		scan_all(&cs, bad, 1)
		assert cs.has_failed()
	}
}

fn test_decode_chunked() {
	body := '4\r\nWiki\r\n6;ext=1\r\npedia \r\nE\r\nin \r\n\r\nchunks.\r\n0\r\nX-Trailer: t\r\n\r\nNEXT'.clone()
	n :: http.decode_chunked(body.str, int(body.len))
	assert http.raw_str(body.str, n) == 'Wikipedia in \r\n\r\nchunks.'
	empty := '0\r\n\r\n'.clone()
	assert http.decode_chunked(empty.str, int(empty.len)) == 0
	cut := '4\r\nWi'.clone()
	assert http.decode_chunked(cut.str, int(cut.len)) == -1
	bad := 'z\r\n\r\n'.clone()
	assert http.decode_chunked(bad.str, int(bad.len)) == -1
	context.@allocator.free(body.str)
	context.@allocator.free(empty.str)
	context.@allocator.free(cut.str)
	context.@allocator.free(bad.str)
}

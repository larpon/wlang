$import encoding.toml.input
$import encoding.toml.scanner

c_scan_config :: scanner.Config{
	input: input.Config{
		text: 'abc'
	}
}

fn test_remaining() {
	s := scanner.new(c_scan_config) or { panic(err.msg()) }
	assert s.remaining() == 3
	s.next()
	s.next()
	assert s.remaining() == 1
	s.next()
	assert s.remaining() == 0
	s.next()
	s.next()
	assert s.remaining() == 0
	s.reset()
	assert s.remaining() == 3
}

fn test_next() {
	s := scanner.new(c_scan_config) or { panic(err.msg()) }
	assert s.next() == `a`
	assert s.next() == `b`
	assert s.next() == `c`
	assert s.next() == scanner.end_of_text
	assert s.next() == scanner.end_of_text
}

fn test_skip() {
	s := scanner.new(c_scan_config) or { panic(err.msg()) }
	assert s.next() == `a`
	s.skip()
	assert s.next() == `c`
	assert s.next() == scanner.end_of_text
}

fn test_skip_n() {
	s := scanner.new(c_scan_config) or { panic(err.msg()) }
	s.skip_n(2)
	assert s.next() == `c`
	assert s.next() == scanner.end_of_text
}

fn test_at() {
	s := scanner.new(c_scan_config) or { panic(err.msg()) }
	assert s.at() == `a`
	assert s.at() == `a`
	assert s.next() == `a`
	assert s.next() == `b`
	assert s.next() == `c`
	assert s.next() == scanner.end_of_text
}

fn test_peek() {
	s := scanner.new(c_scan_config) or { panic(err.msg()) }
	assert s.peek(0) == `a`
	assert s.peek(1) == `b`
	assert s.peek(2) == `c`
	assert s.peek(3) == scanner.end_of_text
	assert s.peek(4) == scanner.end_of_text
	assert s.next() == `a`
	assert s.next() == `b`
	assert s.next() == `c`
	assert s.next() == scanner.end_of_text
}

fn test_reset() {
	s := scanner.new(c_scan_config) or { panic(err.msg()) }
	assert s.next() == `a`
	s.next()
	s.next()
	assert s.next() == scanner.end_of_text
	s.reset()
	assert s.next() == `a`
}

c_multiline_string_config :: scanner.Config{
	input: input.Config{
		text: '"""abc\r\ndef\n123"""'
	}
}

fn test_multiline_string() {
	s := scanner.new(c_multiline_string_config) or { panic(err.msg()) }
	tok := s.scan() or { panic(err.msg()) }
	assert tok.kind == .quoted
	assert tok.lit.contains('abc')
	assert tok.lit.contains('def')
	assert tok.lit.contains('123')
}

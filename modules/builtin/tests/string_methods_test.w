fn test_repeat() {
	assert 'ab'.repeat(3) == 'ababab'
	assert 'x'.repeat(5) == 'xxxxx'

	// count == 1 returns a clone of the original
	assert 'hello'.repeat(1) == 'hello'

	// count <= 0 returns an empty string
	assert 'ab'.repeat(0) == ''
	assert 'ab'.repeat(-2) == ''
	assert 'ab'.repeat(0).len == 0
}

fn test_substr() {
	s := 'hello world'
	assert s.substr(0, 5) == 'hello'
	assert s.substr(6, 11) == 'world'
	assert s.substr(0, 11) == 'hello world'
}

fn test_int() {
	assert '42'.int() == 42
	assert '-7'.int() == -7
	assert '+15'.int() == 15
	assert '0x1A'.int() == 26
	assert '0b101'.int() == 5
	assert '0o17'.int() == 15
	assert '1_000'.int() == 1000
	assert '10abc'.int() == 10
	assert ''.int() == 0
}

fn test_fields() {
	assert 'a bcde'.fields() == ['a', 'bcde']
	assert '  sss \t  ssss '.fields() == ['sss', 'ssss']
	assert '\n xyz \t abc   def'.fields() == ['xyz', 'abc', 'def']
	assert 'hello'.fields() == ['hello']
	assert ''.fields().len == 0
}

fn test_split_into_lines() {
	line_content := 'line content'
	for text in [
		'${line_content}\r${line_content}\r${line_content}',
		'${line_content}\r\n${line_content}\r\n${line_content}',
		'${line_content}\n${line_content}\n${line_content}',
		'${line_content}\n${line_content}\r\n${line_content}',
	] {
		lines :: text.split_into_lines()
		assert lines.len == 3
		for line in lines {
			assert line == line_content
		}
	}
	assert 'a\n\nb'.split_into_lines() == ['a', '', 'b']
	assert 'a\r\n'.split_into_lines() == ['a']
	assert ''.split_into_lines().len == 0
}

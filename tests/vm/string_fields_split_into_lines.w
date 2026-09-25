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
		lines := text.split_into_lines()
		assert lines.len == 3
		for line in lines {
			assert line == line_content
		}
	}
	assert 'a\n\nb'.split_into_lines() == ['a', '', 'b']
	assert 'a\r\n'.split_into_lines() == ['a']
	assert ''.split_into_lines().len == 0
}

fn main() {
	test_fields()
	test_split_into_lines()
	println('ok')
}

$import mem
$import os

fn test_shell_words() {
	a := mem.default_allocator()
	assert os.shell_words('', allocator: a) == []string{}
	assert os.shell_words('  -a\t-b  ', allocator: a) == ['-a', '-b']
	assert os.shell_words('-DMSG="a b" -DQ=\'x "y"\'', allocator: a) == ['-DMSG=a b', '-DQ=x "y"']
	assert os.shell_words('"a \\"q\\" \\\\" b\\ c', allocator: a) == ['a "q" \\', 'b c']
	// Windows keep `\`
	assert os.shell_words('-IC:\\SDL3\\include "-LC:\\Program Files\\x" -DQ=\\"y\\"', windows: true, allocator: a) == [
		'-IC:\\SDL3\\include',
		'-LC:\\Program Files\\x',
		'-DQ="y"',
	]
}

fn test_shell_text() {
	a := mem.default_allocator()
	args := ['-include', 'my config.h', "it's", 'a"b', '-DX=\$(Y)', 'C:\\dir\\', '']
	assert os.shell_words(os.shell_text(args, a), allocator: a) == args
}

fn test_shell_text_quotes_only_if_needed() {
	a := mem.default_allocator()
	assert os.shell_text(['gcc', '-O2', '-I/x/include', 'a.c', '-o', 'out'], a) == 'gcc -O2 -I/x/include a.c -o out'
	assert os.shell_text(['-DMSG=a b', ''], a) == "'-DMSG=a b' ''"
}

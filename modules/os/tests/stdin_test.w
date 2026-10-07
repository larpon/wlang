$test {
	os: nix
}

$import os

fn reader_cmd(mode string) string {
	a :: context.@allocator
	wlang :: os.getenv('W_EXE', a) or { 'cmd/wlang' } // TODO: make an official module for locating the W (w.locate ??) compiler + modules
	backend :: $if @backend.c { 'c' } $else { 'vm' }
	reader :: os.join_path(os.dir(@code.file, a), 'testdata', 'stdin_reader.w', a)
	return '${wlang} -b ${backend} run ${reader} ${mode}'
}

fn run_reader(input string, mode string) string {
	r :: os.execute("printf '${input}' | ${reader_cmd(mode)}", context.@allocator)
	assert r.exit_code == 0
	return r.output
}

fn test_get_line() {
	assert run_reader('a\\nb\\r\\nc', 'get_line') == '[a]\n[b]\n[c]\nnone\n'
	assert run_reader('', 'get_line') == 'none\n'
	assert run_reader('\\n\\n', 'get_line') == '[]\n[]\nnone\n'
}

fn test_fd_read_full() {
	assert run_reader('abc', 'fd_read_full') == 'error: fd_read_full: input ended after 3 of 8 bytes\n'
	assert run_reader('12345678', 'fd_read_full') == 'ok\n'
}

fn test_is_atty() {
	assert run_reader('', 'is_atty') == 'false\n'
}

fn test_input() {
	assert run_reader('bob\\n', 'input') == 'x: |bob|\n'
}

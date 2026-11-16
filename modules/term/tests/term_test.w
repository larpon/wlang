$import term

fn test_get_terminal_size() {
	sz :: term.get_terminal_size()
	assert sz.cols > 0
	assert sz.rows > 0
}

fn test_h_divider() {
	divider :: term.h_divider('-')
	assert divider.len > 0
	assert divider.str[0] == u8(`-`)
	assert divider.str[divider.len - 1] == u8(`-`)
	assert divider.len == u32(term.get_terminal_size().cols)
}

fn test_h_divider_multiple_characters() {
	xdivider := term.h_divider('abc')
	assert xdivider.len > 0
	assert xdivider.contains('abcabc')
}

fn test_header() {
	divider :: term.h_divider('-')
	term_width :: divider.len
	assert term_width > 0
	empty_header :: term.header('', '-')
	short_header :: term.header('reasonable header', '-')
	long := 'abc '.repeat(500)
	very_long_header :: term.header(long, '-')
	long_2 := 'abcd '.repeat(500)
	very_long_header_2 :: term.header(long_2, '-')
	assert term_width == empty_header.len
	assert term_width == short_header.len
	assert term_width == very_long_header.len
	assert term_width == very_long_header_2.len
	assert term_width == term.header('1234', '_-/\\/\\').len
}

fn test_strip_ansi() {
	string_list :: [
		'abc',
		term.bold('abc'),
		term.yellow('abc'),
		term.bold(term.red('abc')),
		term.strikethrough(term.inverse(term.dim(term.bold(term.bright_bg_blue('abc'))))),
	]
	for s in string_list {
		assert term.strip_ansi(s) == 'abc'
	}
}

fn test_color_and_format_functions() {
	assert term.bold('B') == '\x1b[1mB\x1b[22m'
	assert term.red('x') == '\x1b[31mx\x1b[39m'
	assert term.bg_blue('y') == '\x1b[44my\x1b[49m'
	assert term.bright_red('z') == '\x1b[91mz\x1b[39m'
	assert term.format_esc('0') == '\x1b[0m'
	assert term.rgb(0, 255, 0, 'g') == '\x1b[38;2;0;255;0mg\x1b[39m'
	assert term.hex(0x0000ff, 'b') == '\x1b[38;2;0;0;255mb\x1b[39m'
}

fn stop_after_3(f u64) bool {
	return f < u64(3)
}

fn stop_after_2(f u64) bool {
	return f < u64(2)
}

fn test_render_loop_runs_configured_frames() {
	assert term.Loop{
		interval_ms: 0
		frame_fn:    stop_after_3
	}.run() == u64(3)
	assert term.Loop{
		interval_ms: 1
		frame_fn:    stop_after_2
	}.run() == u64(2)
}

fn test_utf8_len() {
	// `utf8_len` takes the inverted first byte, like V's `utf8_getchar` passes it
	assert term.utf8_len(~u8(`a`)) == 0
	assert term.utf8_len(~u8(0xc3)) == 2
	assert term.utf8_len(~u8(0xe3)) == 3
	assert term.utf8_len(~u8(0xf0)) == 4
}

fn test_parse_key() {
	assert term.parse_key([]u8{}).code == .none
	assert term.parse_key([u8(`a`)]).code == .char
	assert term.parse_key([u8(`a`)]).ch == u8(`a`)
	assert term.parse_key([u8(` `)]).ch == u8(` `)
	assert term.parse_key([u8(13)]).code == .enter
	assert term.parse_key([u8(127)]).code == .backspace
	assert term.parse_key([u8(9)]).code == .tab
	assert term.parse_key([u8(27)]).code == .escape
	assert term.parse_key([u8(27), `[`, `A`]).code == .up
	assert term.parse_key([u8(27), `[`, `B`]).code == .down
	assert term.parse_key([u8(27), `[`, `C`]).code == .right
	assert term.parse_key([u8(27), `O`, `D`]).code == .left
	assert term.parse_key([u8(27), `[`, `3`, `~`]).code == .delete
	ctrl_c :: term.parse_key([u8(3)])
	assert ctrl_c.code == .char && ctrl_c.ctrl && ctrl_c.ch == u8(`c`)
}

fn test_raw_mode_without_terminal() {
	mode := term.enable_raw_mode() or { return }
	term.read_key()
	mode.restore()
}

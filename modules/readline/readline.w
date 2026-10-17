// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENCE

// Serves as a more advanced input method based on the work of https://github.com/AmokHuginnsson/replxx

$import mem
$import os
$import term
$import term.termios
$import encoding.utf8.east_asian

libc :: $system_library 'libc'
$c libc {
	#include <signal.h>
	#include <unistd.h>
	$flag .ld -lc
}

fn c_raise(sig i32) i32 $foreign libc 'raise'

fn c_getppid() i32 $foreign libc 'getppid'

fn c_kill(pid i32, sig i32) i32 $foreign libc 'kill'

fn c_fflush(stream &void) int $foreign libc 'fflush'

// NOTE: port: the host reads it from `<signal.h>` (`C.SIGSTOP`)
$if @os.macos {
	c_sigstop :: i32(17)
} $else {
	c_sigstop :: i32(19)
}

// Winsize stores the screen information on Linux.
struct Winsize {
	ws_row    u16
	ws_col    u16
	ws_xpixel u16
	ws_ypixel u16
}

// Readline is the key struct for reading and holding user input via a terminal.
// TODO: missing V's `completion_callback` fn field is not yet ported
pub struct Readline {
	is_raw                 bool
	orig_termios           termios.Termios // Linux
	current                []rune // Line being edited
	cursor                 int // Cursor position
	overwrite              bool
	cursor_row_offset      int
	prompt                 string
	prompt_offset          int
	previous_lines         [][]rune
	skip_empty             bool // skip the empty lines when calling .history_previous()
	search_index           int
	is_tty                 bool
	last_prefix_completion []rune
	last_completion_offset int
	completion_list        []string
	allocator              mem.Allocator
}

// Action defines what actions to be executed.
enum Action {
	eof
	nothing
	insert_character
	commit_line
	delete_left
	delete_right
	delete_word_left
	delete_line
	move_cursor_left
	move_cursor_right
	move_cursor_start
	move_cursor_end
	move_cursor_word_left
	move_cursor_word_right
	history_previous
	history_next
	overwrite
	clear_screen
	suspend
	completion
}

// enable_raw_mode enables the raw mode of the terminal.
// In raw mode all key presses are directly sent to the program and no interpretation is done.
// Please note that `enable_raw_mode` catches the `SIGUSER` (CTRL + C) signal.
// For a method that does please see `enable_raw_mode_nosig`.
pub fn (r &Readline) enable_raw_mode() {
	$if @os.windows {
		// the Windows console has no termios raw mode
		r.is_tty = false
		r.is_raw = false
	} $else {
		if termios.tcgetattr(0, &r.orig_termios) != 0 {
			r.is_tty = false
			r.is_raw = false
			return
		}
		raw := r.orig_termios
		// println('> r.orig_termios: ${r.orig_termios}')
		// println('>            raw: ${raw}')
		raw.c_iflag = raw.c_iflag & termios.invert(termios.c_brkint | termios.c_icrnl | termios.c_inpck | termios.c_istrip | termios.c_ixon)
		raw.c_cflag = raw.c_cflag | termios.flag(termios.c_cs8)
		raw.c_lflag = raw.c_lflag & termios.invert(termios.c_echo | termios.c_icanon | termios.c_iexten | termios.c_isig)
		raw.c_cc[termios.c_vmin] = u8(1)
		raw.c_cc[termios.c_vtime] = u8(0)
		termios.tcsetattr(0, termios.c_tcsadrain, &raw)
		// println('>   after    raw: ${raw}')
		r.is_raw = true
		r.is_tty = true
	}
}

// enable_raw_mode_nosig enables the raw mode of the terminal.
// In raw mode all key presses are directly sent to the program and no interpretation is done.
// Please note that `enable_raw_mode_nosig` does not catch the `SIGUSER` (CTRL + C) signal
// as opposed to `enable_raw_mode`.
pub fn (r &Readline) enable_raw_mode_nosig() {
	$if @os.windows {
		r.is_tty = false
		r.is_raw = false
	} $else {
		if termios.tcgetattr(0, &r.orig_termios) != 0 {
			r.is_tty = false
			r.is_raw = false
			return
		}
		raw := r.orig_termios
		raw.c_iflag = raw.c_iflag & termios.invert(termios.c_brkint | termios.c_icrnl | termios.c_inpck | termios.c_istrip | termios.c_ixon)
		raw.c_cflag = raw.c_cflag | termios.flag(termios.c_cs8)
		raw.c_lflag = raw.c_lflag & termios.invert(termios.c_echo | termios.c_icanon | termios.c_iexten)
		raw.c_cc[termios.c_vmin] = u8(1)
		raw.c_cc[termios.c_vtime] = u8(0)
		termios.tcsetattr(0, termios.c_tcsadrain, &raw)
		r.is_raw = true
		r.is_tty = true
	}
}

// disable_raw_mode disables the raw mode of the terminal.
// For a description of raw mode please see the `enable_raw_mode` method.
pub fn (r &Readline) disable_raw_mode() {
	$if @os.windows {
		r.is_raw = false
	} $else {
		if r.is_raw {
			termios.tcsetattr(0, termios.c_tcsadrain, &r.orig_termios)
			r.is_raw = false
		}
	}
}

// read_char reads a single character.
pub fn (r &Readline) read_char() !int {
	c := term.utf8_getchar() or { return error('end of input') }
	return c
}

// read_line_utf8 blocks execution in a loop and awaits user input
// characters from a terminal until `EOF` or `Enter` key is encountered
// in the input stream.
// read_line_utf8 returns the complete UTF-8 input line as an UTF-32 encoded `[]rune` or
// an error if the line is empty.
// The `prompt` `string` is output as a prefix text for the input capturing.
// read_line_utf8 is the main method of the `readline` module and `Readline` struct.
pub fn (r &Readline) read_line_utf8(prompt string) ![]rune {
	al := r.allocator
	r.current = []rune{@allocator: al}
	r.cursor = 0
	r.prompt = prompt
	r.search_index = 0
	r.prompt_offset = get_prompt_offset(prompt)
	if r.previous_lines.len <= 1 {
		r.previous_lines << []rune{@allocator: al}
		r.previous_lines << []rune{@allocator: al}
	} else {
		r.previous_lines[0] = []rune{@allocator: al}
	}
	$if @os.windows {
		// no raw mode
		print(r.prompt)
		c_fflush(os.stdout())
		for {
			c := r.read_char() or { break }
			if c == `\n` {
				break
			}
			if c != `\r` {
				r.current << rune(c)
			}
		}
		if r.current.len == 0 {
			return error('empty line')
		}
		return r.current
	}
	if !r.is_raw {
		r.enable_raw_mode()
	}
	print(r.prompt)
	for {
		c_fflush(os.stdout())
		c := r.read_char()!
		a := r.analyse(c)
		if r.execute(a, c) {
			break
		}
	}
	r.previous_lines[0] = []rune{@allocator: al}
	r.search_index = 0
	r.disable_raw_mode()
	if r.current.len == 0 {
		return error('empty line')
	} else {
		if r.current[r.current.len - 1] == `\n` {
			_ = r.current.pop()
		}
	}
	return r.current
}

// read_line does the same as `read_line_utf8` but returns user input as a `string`.
// (As opposed to `[]rune` returned by `read_line_utf8`).
pub fn (r &Readline) read_line(prompt string) !string {
	s := r.read_line_utf8(prompt)!
	return s.str(r.allocator)
}

// read_line_utf8 blocks execution in a loop and awaits user input
// characters from a terminal until `EOF` or `Enter` key is encountered
// in the input stream.
// read_line_utf8 returns the complete UTF-8 input line as an UTF-32 encoded `[]rune` or
// an error if the line is empty.
// The `prompt` `string` is output as a prefix text for the input capturing.
// read_line_utf8 is the main method of the `readline` module and `Readline` struct.
// NOTE that this version of `read_line_utf8` is a standalone function without
// persistent functionalities (e.g. history).
pub fn read_line_utf8(prompt string, a mem.Allocator) ![]rune {
	r := Readline{
		allocator: __pick_allocator(a, context.@allocator)
	}
	s := r.read_line_utf8(prompt)!
	return s
}

// read_line does the same as `read_line_utf8` but returns user input as a `string`.
// (As opposed to `[]rune` as returned by `read_line_utf8`).
// NOTE that this version of `read_line` is a standalone function without
// persistent functionalities (e.g. history).
pub fn read_line(prompt string, a mem.Allocator) !string {
	r := Readline{
		allocator: __pick_allocator(a, context.@allocator)
	}
	s := r.read_line(prompt)!
	return s
}

// analyse returns an `Action` based on the type of input byte given in `c`.
fn (r &Readline) analyse(c int) Action {
	if c > 255 {
		return Action.insert_character
	}
	b := u8(c)
	if b == `\0` || b == u8(0x3) || b == u8(0x4) || b == u8(255) {
		return .eof
	}
	// NUL, End of Text, End of Transmission
	if b == `\n` || b == `\r` {
		r.last_prefix_completion.clear()
		return .commit_line
	}
	if b == `\t` {
		return .completion
	}
	if b == `\f` {
		return .clear_screen
	}
	// CTRL + L
	if b == u8(8) || b == u8(127) {
		return .delete_left
	}
	// BS, DEL
	if b == u8(27) {
		return r.analyse_control()
	}
	// ESC
	if b == u8(21) {
		return .delete_line
	}
	// CTRL + U
	if b == u8(23) {
		return .delete_word_left
	}
	// CTRL + W
	if b == u8(1) {
		return .move_cursor_start
	}
	// ^A
	if b == u8(5) {
		return .move_cursor_end
	}
	// ^E
	if b == u8(26) {
		return .suspend
	}
	// CTRL + Z, SUB
	if c >= int(` `) {
		r.last_prefix_completion.clear()
		return Action.insert_character
	}
	return Action.nothing
}

// analyse_control returns an `Action` based on the type of input read by `read_char`.
fn (r &Readline) analyse_control() Action {
	c := r.read_char() or { panic('Control sequence incomplete') }
	if u8(c) == `[` {
		sequence := r.read_char() or { panic('Control sequence incomplete') }
		s := u8(sequence)
		if s == `C` {
			return .move_cursor_right
		}
		if s == `D` {
			return .move_cursor_left
		}
		if s == `B` {
			return .history_next
		}
		if s == `A` {
			return .history_previous
		}
		if s == `H` {
			return .move_cursor_start
		}
		if s == `F` {
			return .move_cursor_end
		}
		if s == `1` {
			return r.analyse_extended_control()
		}
		if s == `2` || s == `3` {
			return r.analyse_extended_control_no_eat(s)
		}
	}

	return .nothing
}

// analyse_extended_control returns an `Action` based on the type of input read by `read_char`.
// analyse_extended_control specialises in cursor control.
fn (r &Readline) analyse_extended_control() Action {
	_ := r.read_char() or { panic('Control sequence incomplete') } // Removes ;
	c := r.read_char() or { panic('Control sequence incomplete') }
	if u8(c) == `5` {
		direction := r.read_char() or { panic('Control sequence incomplete') }
		if u8(direction) == `C` {
			return .move_cursor_word_right
		}
		if u8(direction) == `D` {
			return .move_cursor_word_left
		}
	}
	return .nothing
}

// analyse_extended_control_no_eat returns an `Action` based on the type of input byte given in `c`.
// analyse_extended_control_no_eat specialises in detection of delete and insert keys.
fn (r &Readline) analyse_extended_control_no_eat(last_c u8) Action {
	c := r.read_char() or { panic('Control sequence incomplete') }
	if u8(c) == `~` {
		if last_c == `3` {
			return .delete_right
		}
		// Suppr key
		if last_c == `2` {
			return .overwrite
		}
	}
	return .nothing
}

// execute executes the corresponding methods on `Readline` based on `a Action` and `c int` arguments.
fn (r &Readline) execute(a Action, c int) bool {
	match a {
		.eof { return r.eof() }
		.insert_character { r.insert_character(c) }
		.commit_line { return r.commit_line() }
		.delete_left { r.delete_character() }
		.delete_right { r.suppr_character() }
		.delete_line { r.delete_line() }
		.delete_word_left { r.delete_word_left() }
		.move_cursor_left { r.move_cursor_left() }
		.move_cursor_right { r.move_cursor_right() }
		.move_cursor_start { r.move_cursor_start() }
		.move_cursor_end { r.move_cursor_end() }
		.move_cursor_word_left { r.move_cursor_word_left() }
		.move_cursor_word_right { r.move_cursor_word_right() }
		.history_previous { r.history_previous() }
		.history_next { r.history_next() }
		.overwrite { r.switch_overwrite() }
		.clear_screen { r.clear_screen() }
		.suspend { r.suspend() }
		.completion { r.completion() }
		else {}
	}
	return false
}

// get_screen_columns returns the number of columns (`width`) in the terminal.
fn get_screen_columns() int {
	$if @os.windows {
		return 80
	} $else {
		ws := Winsize{}
		cols := if termios.ioctl(1, termios.c_tiocgwinsz, &ws) == -1 { 80 } else { int(ws.ws_col) }
		return cols
	}
}

// shift_cursor warps the cursor to `xpos` with `yoffset`.
fn shift_cursor(xpos int, yoffset int) {
	if yoffset != 0 {
		if yoffset > 0 {
			term.cursor_down(yoffset)
		} else {
			term.cursor_up(-yoffset)
		}
	}
	// Absolute X position
	print('\x1b[${xpos + 1}G'@temp)
}

// calculate_screen_position returns a position `[x, y]int` based on various terminal attributes.
fn calculate_screen_position(x_in int, y_in int, screen_columns int, char_count int, inp [2]int) [2]int {
	out := inp
	x := x_in
	y := y_in
	out[0] = x
	out[1] = y
	chars_remaining := char_count
	for chars_remaining > 0 {
		chars_this_row := if (x + chars_remaining) < screen_columns {
			chars_remaining
		} else {
			screen_columns - x
		}
		out[0] = x + chars_this_row
		out[1] = y
		chars_remaining -= chars_this_row
		x = 0
		y++
	}
	if out[0] == screen_columns {
		out[0] = 0
		out[1]++
	}
	return out
}

// get_prompt_offset computes the length of the `prompt` `string` argument.
fn get_prompt_offset(prompt string) int {
	len := 0
	for i := 0; i < int(prompt.len); i++ {
		if prompt.str[i] == `\e` {
			for i < int(prompt.len) && prompt.str[i] != `m` {
				i++
			}
		} else {
			len = len + 1
		}
	}
	return int(prompt.len) - len
}

// refresh_line redraws the current line, including the prompt.
fn (r &Readline) refresh_line() {
	al := r.allocator
	end_of_input := [2]int{}
	last_prompt_line := if r.prompt.contains('\n') {
		r.prompt.all_after_last('\n', al)
	} else {
		r.prompt
	}
	last_prompt_width := east_asian.display_width(last_prompt_line, 1)
	current := r.current.str(al)
	current_width := east_asian.display_width(current, 1)
	prefix := r.current.range(0, r.cursor, al)
	prefix_str := prefix.str(al)
	cursor_prefix_width := east_asian.display_width(prefix_str, 1)

	end_of_input = calculate_screen_position(last_prompt_width, 0, get_screen_columns(), current_width, end_of_input)
	for _, ch in r.current {
		if ch == `\n` {
			end_of_input[1]++
		}
	}
	cursor_pos := [2]int{}
	cursor_pos = calculate_screen_position(last_prompt_width, 0, get_screen_columns(), cursor_prefix_width, cursor_pos)
	shift_cursor(0, -r.cursor_row_offset)
	term.erase_to_end()
	print(last_prompt_line)
	print(current)
	if end_of_input[0] == 0 && end_of_input[1] > 0 {
		print('\n')
	}
	shift_cursor(cursor_pos[0], -(end_of_input[1] - cursor_pos[1]))
	r.cursor_row_offset = cursor_pos[1]
}

// eof ends the line *without* a newline.
fn (r &Readline) eof() bool {
	r.previous_lines.insert(1, r.current)
	r.cursor = r.current.len
	if r.is_tty {
		r.refresh_line()
	}
	return true
}

// insert_character inserts the character `c` at current cursor position.
fn (r &Readline) insert_character(c int) {
	if !r.overwrite || r.cursor == r.current.len {
		r.current.insert(r.cursor, rune(c))
	} else {
		r.current[r.cursor] = rune(c)
	}
	r.cursor++
	// Refresh the line to add the new character
	if r.is_tty {
		r.refresh_line()
	}
}

// Removes the character behind cursor.
fn (r &Readline) delete_character() {
	if r.cursor <= 0 {
		return
	}
	r.cursor--
	r.current.delete(r.cursor)
	r.refresh_line()
	r.completion_clear()
}

fn (r &Readline) delete_word_left() {
	if r.cursor == 0 {
		return
	}

	orig_cursor := r.cursor
	if r.cursor >= r.current.len {
		r.cursor = r.current.len - 1
	}

	if r.current[r.cursor] != ` ` && r.current[r.cursor - 1] == ` ` {
		r.cursor--
	}

	if r.current[r.cursor] == ` ` {
		for r.cursor > 0 && r.current[r.cursor] == ` ` {
			r.cursor--
		}
		for r.cursor > 0 && r.current[r.cursor - 1] != ` ` {
			r.cursor--
		}
	} else {
		for r.cursor > 0 {
			if r.current[r.cursor - 1] == ` ` {
				break
			}
			r.cursor--
		}
	}

	// NOTE: port: V's `delete_many(r.cursor, orig_cursor - r.cursor)`
	for k := 0; k < orig_cursor - r.cursor; k++ {
		r.current.delete(r.cursor)
	}
	r.refresh_line()
	r.completion_clear()
}

fn (r &Readline) delete_line() {
	r.current = []rune{@allocator: r.allocator}
	r.cursor = 0
	r.refresh_line()
	r.completion_clear()
}

// suppr_character removes (suppresses) the character in front of the cursor.
fn (r &Readline) suppr_character() {
	if r.cursor >= r.current.len {
		return
	}
	r.current.delete(r.cursor)
	r.refresh_line()
}

// commit_line adds a line break and then stops the main loop.
fn (r &Readline) commit_line() bool {
	r.previous_lines.insert(1, r.current)
	r.current << `\n`
	r.cursor = r.current.len
	if r.is_tty {
		r.refresh_line()
		println('')
	}
	return true
}

// move_cursor_left moves the cursor relative one cell to the left.
fn (r &Readline) move_cursor_left() {
	if r.cursor > 0 {
		r.cursor--
		r.refresh_line()
	}
}

// move_cursor_right moves the cursor relative one cell to the right.
fn (r &Readline) move_cursor_right() {
	if r.cursor < r.current.len {
		r.cursor++
		r.refresh_line()
	}
}

// move_cursor_start moves the cursor to the beginning of the current line.
fn (r &Readline) move_cursor_start() {
	r.cursor = 0
	r.refresh_line()
}

// move_cursor_end moves the cursor to the end of the current line.
fn (r &Readline) move_cursor_end() {
	r.cursor = r.current.len
	r.refresh_line()
}

// is_break_character returns true if the character is considered as a word-breaking character.
fn (r &Readline) is_break_character(c rune) bool {
	break_characters := ' \t\v\f\a\b\r\n`~!@#$%^&*()-=+[{]}\\|;:\'",<.>/?'
	for i := 0; i < int(break_characters.len); i++ {
		if rune(break_characters.str[i]) == c {
			return true
		}
	}
	return false
}

// move_cursor_word_left moves the cursor relative one word length worth to the left.
fn (r &Readline) move_cursor_word_left() {
	if r.cursor > 0 {
		for r.cursor > 0 && r.is_break_character(r.current[r.cursor - 1]) {
			r.cursor--
		}
		for r.cursor > 0 && !r.is_break_character(r.current[r.cursor - 1]) {
			r.cursor--
		}
		r.refresh_line()
	}
}

// move_cursor_word_right moves the cursor relative one word length worth to the right.
fn (r &Readline) move_cursor_word_right() {
	if r.cursor < r.current.len {
		for r.cursor < r.current.len && r.is_break_character(r.current[r.cursor]) {
			r.cursor++
		}
		for r.cursor < r.current.len && !r.is_break_character(r.current[r.cursor]) {
			r.cursor++
		}
		r.refresh_line()
	}
}

// switch_overwrite toggles Readline `overwrite` mode on/off.
fn (r &Readline) switch_overwrite() {
	r.overwrite = !r.overwrite
}

// clear_screen clears the current terminal window contents and positions the cursor at top left.
fn (r &Readline) clear_screen() {
	term.set_cursor_position(x: 1, y: 1)
	term.erase_clear()
	r.refresh_line()
}

// history_previous sets current line to the content of the previous line in the history buffer.
fn (r &Readline) history_previous() {
	if r.search_index + 2 >= r.previous_lines.len {
		return
	}
	if r.search_index == 0 {
		r.previous_lines[0] = r.current
	}
	r.search_index++
	prev_line := r.previous_lines[r.search_index]
	if r.skip_empty && prev_line.len == 0 {
		r.history_previous()
	} else {
		r.current = prev_line
		r.cursor = r.current.len
		r.refresh_line()
	}
}

// history_next sets current line to the content of the next line in the history buffer.
fn (r &Readline) history_next() {
	if r.search_index <= 0 {
		return
	}
	r.search_index--
	r.current = r.previous_lines[r.search_index]
	r.cursor = r.current.len
	r.refresh_line()
}

// completion implements the tab completion feature
fn (r &Readline) completion() {
	al := r.allocator
	// check if completion is used
	if r.completion_list.len == 0 {
		return
	}
	// use last prefix for completion or current input
	prefix := if r.last_prefix_completion.len > 0 { r.last_prefix_completion } else { r.current }
	if prefix.len == 0 {
		return
	}
	// filtering by prefix
	sprefix := prefix.str(al)
	opts := []string{@allocator: al}
	for _, it in r.completion_list {
		if it.starts_with(sprefix) {
			opts << it
		}
	}
	if opts.len == 0 {
		r.completion_clear()
		return
	}

	// moving for next possible completion match using saved prefix
	if r.last_prefix_completion.len != 0 {
		if opts.len > r.last_completion_offset + 1 {
			r.last_completion_offset += 1
		} else {
			// reset for initial option in completion list
			r.last_completion_offset = 0
		}
	} else {
		// save current prefix before tab'ing
		r.last_prefix_completion = r.current
	}

	// set the text to the current completion match in the completion list
	r.current = opts[r.last_completion_offset].runes(al)
	r.cursor = r.current.len
	r.refresh_line()
}

// completion_clear resets the completion state
fn (r &Readline) completion_clear() {
	r.last_prefix_completion.clear()
	r.last_completion_offset = 0
}

// suspend sends the `SIGSTOP` signal to the terminal.
fn (r &Readline) suspend() {
	$if @os.windows {
		return
	} $else {
		wchild := os.getenv('W_CHILD', r.allocator) or { ''.clone(r.allocator) } // TODO: should W also do this?
		is_standalone := wchild != 'true'
		r.disable_raw_mode()
		if !is_standalone {
			// We have to SIGSTOP the parent wlang process
			ppid := c_getppid()
			c_kill(ppid, c_sigstop)
		}
		c_raise(c_sigstop)
		r.enable_raw_mode()
		r.refresh_line()
		if r.is_tty {
			r.refresh_line()
		}
	}
}

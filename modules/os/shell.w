// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

c_is_windows :: $if @os.windows { true } $else { false }

@[params]
pub struct ShellWordsConfig {
	windows   bool = c_is_windows // assume Windows shell, where e.g. `\` is a path separator
	allocator mem.Allocator
}

// shell_words returns "words" of `line` split like a POSIX shell does, without expansions.
// "words" are separated by blanks, `'...'` are literals, `"..."` keeps blanks and a `\` before `"`, `\`, `$` or backtick are escapes.
// `\` outside quotes escape next character. With `config.windows` a `\` escapes only a `"`.
pub fn shell_words(line string, config ShellWordsConfig) []string {
	a := __pick_allocator(config.allocator, context.@allocator)
	out := []string{@allocator: a}
	word := []u8{@allocator: a}
	in_word := false
	n := int(line.len)
	for i := 0; i < n; i++ {
		c := line[i]
		if c == ` ` || c == `\t` || c == `\n` {
			if in_word {
				out << word.bytestr(a)
				word.clear()
				in_word = false
			}
			continue
		}
		in_word = true
		if c == `'` {
			i++
			for i < n && line[i] != `'` {
				word << line[i]
				i++
			}
		} else if c == `"` {
			i++
			for i < n && line[i] != `"` {
				if line[i] == `\\` && i + 1 < n && (line[i + 1] == `"` || (!config.windows && line[i + 1] in [`\\`, `$`, `\``])) {
					i++
				}
				word << line[i]
				i++
			}
		} else if c == `\\` && i + 1 < n && (!config.windows || line[i + 1] == `"`) {
			i++
			word << line[i]
		} else {
			word << c
		}
	}
	if in_word {
		out << word.bytestr(a)
	}
	word.free()
	return out
}

// shell_text returns the arguments `args` as one text that `shell_words` splits into `args` again.
// An argument of letters, digits and `-_./=:,+@%` is not quoted.
pub fn shell_text(args []string, a mem.Allocator) string {
	sb := strings.new_builder(64, a)
	for i, arg in args {
		if i > 0 {
			sb.write_byte(` `)
		}
		if is_plain_shell_word(arg) {
			sb.write_string(arg)
		} else if !arg.contains("'") {
			// `shell_words` takes the text between `'` as is
			sb.write_string("'${arg}'"@(a))
		} else {
			sb.write_byte(`"`)
			for c in arg {
				if c == `"` || (!c_is_windows && c in [`\\`, `$`, `\``]) {
					sb.write_byte(`\\`)
				}
				sb.write_byte(c)
			}
			sb.write_byte(`"`)
		}
	}
	out :: sb.clone(a)
	sb.free()
	return out
}

// is_plain_shell_word returns `true` if `arg` is not empty and has only letters, digits and `-_./=:,+@%`.
fn is_plain_shell_word(arg string) bool {
	if arg == '' {
		return false
	}
	for c in arg {
		if !(c.is_letter() || c.is_digit() || c in [`-`, `_`, `.`, `/`, `=`, `:`, `,`, `+`, `@`, `%`]) {
			return false
		}
	}
	return true
}

// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import term

// Details contains the optional text printed below a message.
@[params]
pub struct Details {
	details string
}

// Kind is the category of a message. It selects the label and the color of the message.
pub enum Kind {
	error
	warning
	notice
	note
	details
}

// println prints `msg` with the label of `kind` + `details` to STDOUT.
// A `.notice` prints nothing if the program is built with `-d app_no_notices`.
pub fn println(kind Kind, msg string, details Details) {
	if is_muted(kind) {
		return
	}
	print(format(kind, msg, details.details, term.can_show_color_on_stdout(), context.temp_allocator))
}

// eprintln prints `msg` with the label of `kind` + `details` to STDERR.
// A `.notice` prints nothing if the program is built with `-d app_no_notices`.
pub fn eprintln(kind Kind, msg string, details Details) {
	if is_muted(kind) {
		return
	}
	print_to_stderr(kind, msg, details)
}

// fail prints `msg` as an `.error` with `eprintln` and exits with exit code 1.
@[noreturn]
pub fn fail(msg string, details Details) {
	print_to_stderr(.error, msg, details)
	exit(1)
}

// print_to_stderr implements `eprintln`. `fail` calls it instead of `eprintln`, which the VM resolves to the builtin
// `eprintln` (`docs/KNOWN_BUGS.md`).
fn print_to_stderr(kind Kind, msg string, details Details) {
	eprint(format(kind, msg, details.details, term.can_show_color_on_stderr(), context.temp_allocator))
}

// label returns the label of `kind`, like `error:`, in bold and the color of `kind` if `is_colored`.
pub fn label(kind Kind, is_colored bool, a mem.Allocator) string {
	text :: match kind {
		.error { 'error:' }
		.warning { 'warning:' }
		.notice { 'notice:' }
		.note { 'note:' }
		.details { 'details:' }
	}
	if !is_colored {
		return text.clone(a)
	}
	return color(kind, term.bold(text, context.temp_allocator), is_colored, a)
}

// color returns `text` in the color of `kind` if `is_colored`, `.note` has no color.
pub fn color(kind Kind, text string, is_colored bool, a mem.Allocator) string {
	if !is_colored {
		return text.clone(a)
	}
	return match kind {
		.error { term.red(text, a) }
		.warning { term.yellow(text, a) }
		.notice { term.magenta(text, a) }
		.note { text.clone(a) }
		.details { term.bright_blue(text, a) }
	}
}

fn is_muted(kind Kind) bool {
	$if @d.app_no_notices {
		return kind == .notice
	} $else {
		return false
	}
}

// format returns `msg` with the label of `kind` and `details` indented below it, ending with a new line.
fn format(kind Kind, msg string, details string, is_colored bool, a mem.Allocator) string {
	ta :: context.temp_allocator
	text :: '${label(kind, is_colored, ta)} ${msg}\n'@temp
	if details == '' {
		return text.clone(a)
	}
	indented :: details.replace('\n', '\n  ', ta)
	return '${text}${label(.details, is_colored, ta)}\n  ${indented}\n'@(a)
}

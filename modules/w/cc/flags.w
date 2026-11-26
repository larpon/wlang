// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

// Flags are meant as a structured and normalized way to keep track of the flags passed to a C compiler
pub struct Flags {
	include_dirs []string // `-I<dir>`
	defines      []string // `-D<name>` or `-D<name>=<value>` (no `-D`)
	sources      []string // C files
	cflags       []string // other compile arguments
	lib_dirs     []string // `-L<dir>`
	libs         []string // `-l<name>`, without `-l`
	ldflags      []string // other linker arguments (`-framework <name>`, `-Wl,...`, libraries by path etc.)
}

// make_flags returns empty flags allocated via `a`.
pub fn make_flags(a mem.Allocator) Flags {
	return Flags{
		include_dirs: []string{@allocator: a}
		defines:      []string{@allocator: a}
		sources:      []string{@allocator: a}
		cflags:       []string{@allocator: a}
		lib_dirs:     []string{@allocator: a}
		libs:         []string{@allocator: a}
		ldflags:      []string{@allocator: a}
	}
}

pub enum Placement {
	compile
	link
}

// parse_flags returns the flags of the text `cflags` (`-cflags` values, `$flag .c` texts) and `ldflags`.
pub fn parse_flags(cflags []string, ldflags []string, a mem.Allocator) Flags {
	f := make_flags(a)
	for text in cflags {
		f.add_args(os.shell_words(text, allocator: a), .compile, a)
	}
	for text in ldflags {
		f.add_args(os.shell_words(text, allocator: a), .link, a)
	}
	return f
}

// add_text adds other arguments. `placement` selects the section of the compiler args they are placed in.
// See also `add_args_in_order`
// See also `os.shell_words` for how they are sanitized
pub fn (f &Flags) add_text(text string, placement Placement, a mem.Allocator) {
	f.add_args_in_order(os.shell_words(text, allocator: a), placement, a)
}

// add_args_in_order adds the C compiler `args` in order given, placed by `placement`.
// C files are selected as `sources` files.
// NOTE: add_args_in_order is order sensitive for cases like `-l` in `-Wl,--whole-archive -lfoo -Wl,--no-whole-archive`
pub fn (f &Flags) add_args_in_order(args []string, placement Placement, a mem.Allocator) {
	for i := 0; i < args.len; i++ {
		arg := args[i]
		if arg in c_flags_with_value && i + 1 < args.len {
			// E.g. `-include config.c` should not end up as a C file *sigh*...
			f.add_other_arg(arg, placement)
			f.add_other_arg(args[i + 1], placement)
			i++
		} else if is_c_file(arg) {
			add_once(&f.sources, arg)
		} else {
			f.add_other_arg(arg, placement)
		}
	}
}

fn (f &Flags) add_other_arg(arg string, placement Placement) {
	if placement == .link {
		f.ldflags << arg
	} else {
		f.cflags << arg
	}
}

// is_c_file returns `true` if `arg` looks like a C file to compile.
fn is_c_file(arg string) bool {
	return arg.ends_with('.c') && !arg.starts_with('-')
}

c_flags_with_value :: [16]string{
	// known C compiler flags that expects a value
	'-include',
	'-imacros',
	'-isystem',
	'-iquote',
	'-idirafter',
	'-MF',
	'-MT',
	'-MQ',
	'-x',
	'-Xlinker',
	'-Xclang',
	'-Xpreprocessor',
	'-Xassembler',
	'-arch',
	'-target',
	'-framework',
}

// add_args adds C compiler `args` of `$flag`s, placed by `placement`.
// include dirs, defines, C files, library dirs or libraries is added once wherever possible.
// Other arguments are added in occurring order.
pub fn (f &Flags) add_args(args []string, placement Placement, a mem.Allocator) {
	for i := 0; i < args.len; i++ {
		arg := args[i]
		// `-I <dir>` is `-I<dir>`
		has_next_value := arg in ['-I', '-D', '-L', '-l'] && i + 1 < args.len
		value := if has_next_value { args[i + 1] } else { arg.substr(2, int(arg.len), a) }
		if has_next_value {
			i++
		}
		if arg.starts_with('-I') {
			add_once(&f.include_dirs, value)
		} else if arg.starts_with('-D') {
			add_once(&f.defines, value)
		} else if arg.starts_with('-L') {
			add_once(&f.lib_dirs, value)
		} else if arg.starts_with('-l') {
			add_once(&f.libs, value)
		} else if is_c_file(arg) {
			add_once(&f.sources, arg)
		} else {
			f.add_other_arg(arg, placement)
		}
	}
}

// merge merges flags of `other` to `f`.
// include dirs, defines, C files, library dirs or libraries is added once wherever possible.
// Other arguments are added in occurring order.
pub fn (f &Flags) merge(other &Flags) {
	for dir in other.include_dirs {
		add_once(&f.include_dirs, dir)
	}
	for d in other.defines {
		add_once(&f.defines, d)
	}
	for src in other.sources {
		add_once(&f.sources, src)
	}
	for arg in other.cflags {
		f.cflags << arg
	}
	for dir in other.lib_dirs {
		add_once(&f.lib_dirs, dir)
	}
	for lib in other.libs {
		add_once(&f.libs, lib)
	}
	for arg in other.ldflags {
		f.ldflags << arg
	}
}

// compile_args returns compiler arguments. This is usually the flags occurring before linker flags
pub fn (f &Flags) compile_args(a mem.Allocator) []string {
	out := []string{@allocator: a}
	for dir in f.include_dirs {
		out << '-I${dir}'@(a)
	}
	for d in f.defines {
		out << '-D${d}'@(a)
	}
	for arg in f.cflags {
		out << arg
	}
	return out
}

// link_args returns linker arguments. These usually occur after objects.
pub fn (f &Flags) link_args(skipped_libs []string, a mem.Allocator) []string {
	out := []string{@allocator: a}
	for arg in f.ldflags {
		out << arg
	}
	for dir in f.lib_dirs {
		out << '-L${dir}'@(a)
	}
	for lib in f.libs {
		if lib !in skipped_libs {
			out << '-l${lib}'@(a)
		}
	}
	return out
}

// clone returns a copy of `f` allocated via `a`.
pub fn (f &Flags) clone(a mem.Allocator) Flags {
	return Flags{
		include_dirs: clone_strings(f.include_dirs, a)
		defines:      clone_strings(f.defines, a)
		sources:      clone_strings(f.sources, a)
		cflags:       clone_strings(f.cflags, a)
		lib_dirs:     clone_strings(f.lib_dirs, a)
		libs:         clone_strings(f.libs, a)
		ldflags:      clone_strings(f.ldflags, a)
	}
}

// free frees `f`, allocated via `a` (see `clone`).
pub fn (f &Flags) free(a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	for list in [f.include_dirs, f.defines, f.sources, f.cflags, f.lib_dirs, f.libs, f.ldflags] {
		for s in list {
			if s.len > 0 {
				alloc.free(s.str)
			}
		}
		list.free()
	}
}

fn clone_strings(list []string, a mem.Allocator) []string {
	out := []string{cap: list.len, @allocator: a}
	for s in list {
		out << s.clone(a)
	}
	return out
}

fn add_once(list &[]string, value string) {
	if value !in list {
		list << value
	}
}

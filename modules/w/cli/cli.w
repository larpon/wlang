// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

pub enum FlagKind {
	toggle // `-prod` (on/off)
	value // `-o out` last one wins if several encountered
	list // `-d a -d b` all are used
}

pub struct Flag {
	name     string
	short    string
	kind     FlagKind
	help     string
	complete string // shell completion of value, e.g. `vm|c` or `*.png`, see `complete.parse_arg`
}

pub struct Value {
	name  string
	value string
}

pub struct Parsed {
	values      []Value
	flags       []string
	sub_command string
	rest        []string
}

@[params]
pub struct ParseConfig {
	env          string
	sub_commands []string
	program      string
	allocator    mem.Allocator
}

// find returns the `Flag` `arg` of `flags`, or `none`.
pub fn find(flags []Flag, arg string, a mem.Allocator) ?Flag {
	alloc :: __pick_allocator(a, context.@allocator)
	name := arg.substr(1, int(arg.len), alloc)
	defer {
		alloc.free(name.str)
	}
	for f in flags {
		if name == f.name || (f.short != '' && name == f.short) {
			return f
		}
	}
	return none
}

// parse parses the `config.env` flags followed by the command line `args`.
pub fn parse(args []string, flags []Flag, config ParseConfig) !Parsed {
	al := __pick_allocator(config.allocator, context.@allocator)
	all := []string{@allocator: al}
	if config.env != '' {
		env := os.getenv(config.env, al) or { ''.clone(al) }
		for f in os.shell_words(env, allocator: al) {
			all << f
		}
	}
	for arg in args {
		all << arg
	}
	p := Parsed{
		values: []Value{@allocator: al}
		flags:  []string{@allocator: al}
		rest:   []string{@allocator: al}
	}
	i := 0
	for i < all.len {
		arg := all[i]
		if arg.len < 2 || arg[0] != `-` {
			first := i
			if arg in config.sub_commands {
				p.sub_command = arg
				first = i + 1
			}
			for j := first; j < all.len; j++ {
				p.rest << all[j]
			}
			break
		}
		f :: find(flags, arg, al) or {
			if arg.starts_with('--') {
				return error('unknown flag `${arg}`, flags start with a single `-` (`${arg.substr(1, int(arg.len), al).all_before('=', al)}`)'@error)
			}
			return error('unknown flag `${arg}`, see `${config.program} -h`'@error)
		}
		p.flags << arg
		value := ''
		if f.kind != .toggle {
			if i + 1 >= all.len {
				return error('flag `${arg}` needs a value'@error)
			}
			i++
			value = all[i]
			p.flags << value
		}
		p.values << Value{
			name:  f.name
			value: value
		}
		i++
	}
	return p
}

// usage returns `header` followed by a line per flag of `flags`.
pub fn usage(header string, flags []Flag, a mem.Allocator) string {
	al := __pick_allocator(a, context.@allocator)
	lines := []string{@allocator: al}
	lines << header
	for f in flags {
		names :: if f.short != '' { '-${f.short}, -${f.name}'@(al) } else { '-${f.name}'@(al) }
		value :: if f.kind == .toggle { '' } else { ' <value>' }
		head :: '  ${names}${value}'@(al)
		pad :: if head.len < 34 { ' '.repeat(34 - int(head.len), al) } else { '' }
		lines << '${head}${pad}${f.help}'@(al)
	}
	return lines.join('\n', al)
}

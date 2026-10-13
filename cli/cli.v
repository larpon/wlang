// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cli

import os

pub enum FlagKind {
	toggle // `-prod` (on/off)
	value  // `-o out` last one wins if several encountered
	list   // `-d a -d b` all are used
}

pub struct Flag {
pub:
	name  string
	short string
	kind  FlagKind
	help  string
}

pub struct Value {
pub:
	name  string
	value string
}

pub struct Parsed {
pub mut:
	values  []Value
	flags   []string
	command string
	rest    []string
}

@[params]
pub struct ParseConfig {
pub:
	env      string
	commands []string
	program  string
}

// find returns the `Flag` `arg` of `flags`, or `none`.
pub fn find(flags []Flag, arg string) ?Flag {
	name := arg[1..]
	for f in flags {
		if name == f.name || (f.short != '' && name == f.short) {
			return f
		}
	}
	return none
}

// parse parses the `config.env` flags followed by the command line `args`.
pub fn parse(args []string, flags []Flag, config ParseConfig) !Parsed {
	mut all := if config.env != '' { os.getenv(config.env).fields() } else { []string{} }
	all << args
	mut p := Parsed{}
	mut i := 0
	for i < all.len {
		arg := all[i]
		if arg.len < 2 || arg[0] != `-` {
			if arg in config.commands {
				p.command = arg
				p.rest = all[i + 1..].clone()
			} else {
				p.rest = all[i..].clone()
			}
			break
		}
		f := find(flags, arg) or {
			if arg.starts_with('--') {
				return error('unknown flag `${arg}`, flags start with a single `-` (`${arg[1..].all_before('=')}`)')
			}
			return error('unknown flag `${arg}`, see `${config.program} -h`')
		}
		p.flags << arg
		mut value := ''
		if f.kind != .toggle {
			if i + 1 >= all.len {
				return error('flag `${arg}` needs a value')
			}
			i++
			value = all[i]
			p.flags << value
		}
		p.values << Value{f.name, value}
		i++
	}
	return p
}

// usage returns `header` followed by a line per flag of `flags`.
pub fn usage(header string, flags []Flag) string {
	mut lines := [header]
	for f in flags {
		names := if f.short != '' { '-${f.short}, -${f.name}' } else { '-${f.name}' }
		value := if f.kind == .toggle { '' } else { ' <value>' }
		head := '  ${names}${value}'
		lines << head + ' '.repeat(34 - head.len) + f.help
	}
	return lines.join('\n')
}

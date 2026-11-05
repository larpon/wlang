// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import flag
$import mem

tick_hz :: 60
tick_dt :: f32(1.0) / f32(tick_hz)

default_scale :: 3
default_port :: u16(27500)

mode_local :: 0
mode_host :: 1
mode_join :: 2
mode_server :: 3

mode_solo :: 4

default_seed :u32: 0x2545F491

config_arena_bytes :u64: 64 * 1024

struct Config {
	solo      bool @[xdoc: 'one player against the machine']
	local     bool @[xdoc: 'two players, one keyboard']
	host      bool @[xdoc: 'host a game, play as the British']
	peer      string @[long: join; xdoc: 'join the game at HOST[:PORT], play as the German']
	server    bool @[xdoc: 'dedicated host, no window']
	port      u16 @[xdoc: 'UDP port to use']
	scale     int @[xdoc: 'window pixel scale']
	dump_tune bool @[xdoc: 'print the tuning values in force, in tune.txt format']
	help      bool @[short: h; xdoc: 'show this text']
	mode      int @[ignore]
	ok        bool @[ignore]
	usage     bool @[ignore]
}

// make_config maps the command line arguments in `args` to `Config`.
fn make_config(args []string) Config {
	scratch := mem.make_arena(cap: config_arena_bytes)
	defer {
		scratch.free()
	}
	m :: flag.using(Config{
		mode:  mode_local
		port:  default_port
		scale: default_scale
		ok:    true
	}, args, skip: 1, style: .v_flag_parser, allocator: scratch.allocator()) or {
		eprintln('dogfight: ${err.msg()}')
		return Config{}
	}
	c := m.res
	c.peer = c.peer.clone()
	if c.help {
		c.usage = true
		return c
	}
	if m.no_matches.len > 0 {
		eprintln('dogfight: unknown argument "${m.no_matches[0]}"')
		c.ok = false
		return c
	}
	// One mode, and only one, or the game would not know which plane the player flies.
	modes := 0
	if c.solo {
		c.mode = mode_solo
		modes++
	}
	if c.local {
		c.mode = mode_local
		modes++
	}
	if c.host {
		c.mode = mode_host
		modes++
	}
	if c.server {
		c.mode = mode_server
		modes++
	}
	if c.peer != '' {
		c.mode = mode_join
		modes++
	}
	if modes > 1 {
		eprintln('dogfight: pick one of --solo, --local, --host, --join or --server')
		c.ok = false
		return c
	}
	if c.port == 0 {
		eprintln('dogfight: port must be 1..65535')
		c.ok = false
		return c
	}
	if c.scale < 1 || c.scale > 8 {
		eprintln('dogfight: scale must be 1..8')
		c.ok = false
		return c
	}
	if modes == 0 && !c.dump_tune {
		c.usage = true
	}
	return c
}

// usage_text prints how to run the game.
fn usage_text() {
	println("Dogfight - two player WWI air combat, reimplementation of Richard Ling's 1990 Amiga game")
	println('')
	println('Usage:')
	println('  dogfight --solo               one player against the machine')
	println('  dogfight --local              two players, one keyboard')
	println('  dogfight --host [--port N]    host a game, play as the British')
	println('  dogfight --join HOST[:PORT]   join a game, play as the German')
	println('  dogfight --server [--port N]  dedicated host, no window')
	println(options_text())
	println('')
	println('Controls, one player per machine:')
	println('  LEFT / RIGHT    turn anticlockwise / clockwise')
	println('  UP              throttle         DOWN    drop a bomb')
	println('  R-CTRL / RETURN fire             SPACE   pause      ESC  quit')
	println('')
	println('Controls in --local (one keyboard):')
	println('  British (left):  A / D turn, W throttle, S bomb, L-SHIFT fire')
	println('  German (right):  LEFT / RIGHT turn, UP throttle, DOWN bomb, R-CTRL fire')
	println('')
	println('The British plane turns anticlockwise to pull up, the German clockwise.')
}

fn options_text() string {
	return flag.to_doc(Config{},
		style:     .v_flag_parser
		layout:    flag.DocLayout{
			description_padding: 30
			description_width:   54
		}
		options:   flag.DocOptions{
			compact: true
			show:    flag.Show{
				name:        false
				version:     false
				description: false
				footer:      false
			}
		}
		fields:    #{
			'port': 'UDP port to use (default ${default_port})'@temp
			'scale': 'window pixel scale (default ${default_scale})'@temp
		}
		allocator: context.temp_allocator
	) or { '' }
}

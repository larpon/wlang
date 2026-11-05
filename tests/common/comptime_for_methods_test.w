$import time

struct Counter {
	n int
}

@[cmd]
fn (c &Counter) plus_one() int {
	return c.n + 1
}

fn (c &Counter) label(prefix string) string {
	return '${prefix}${c.n}'@temp
}

@[cmd]
fn (c &Counter) plus_two() int {
	return c.n + 2
}

fn (c &Counter) checked() !int {
	if c.n < 0 {
		return error('negative')
	}
	return c.n
}

fn (c &Counter) maybe() ?int {
	return none
}

fn (c &Counter) reset() {
	c.n = 0
}

fn (a &Counter) == (b &Counter) bool {
	return a.n == b.n
}

enum Color {
	red
	green
}

fn (c Color) is_red() bool {
	return c == .red
}

alias CounterFn = fn (c &Counter) int

struct Gauge {
	level int
}

pub fn (g &Gauge) read() int {
	return g.level
}

fn (g &Gauge) calibrate() {
	g.level = 0
}

pub fn (g &Gauge) is_full() bool {
	return g.level >= 100
}

fn method_names(v &$T) string {
	s := ''
	$for m in $typeof(T).methods {
		s = '${s} ${m.name}'@temp
	}
	return s
}

fn run_cmds(v &$T) int {
	sum := 0
	$for m in $typeof(T).methods {
		$if 'cmd' in m.attributes {
			sum += v.$(m.name)()
			g :: T.$(m.name)
			sum += g(v)
		}
	}
	return sum
}

fn test_methods_in_declaration_order() {
	c := Counter{n: 40}
	assert method_names(&c) == ' plus_one label plus_two checked maybe reset'
}

fn test_method_info() {
	s := ''
	$for m in $typeof(Counter).methods {
		s = '${s}${m.name}:${m.params.len}:${m.return_type.name}:${m.is_result}:${m.is_option};'@temp
	}
	assert s == 'plus_one:0:int:false:false;label:1:string:false:false;plus_two:0:int:false:false;checked:0:int:true:false;maybe:0:int:false:true;reset:0:void:false:false;'
	n := 0
	$for m in $typeof(Counter).methods {
		$if m.return_type.kind == .void {
			n++
		}
	}
	assert n == 1
}

fn test_call_and_store_methods() {
	c := Counter{n: 40}
	fns := []CounterFn{}
	sum := 0
	$for m in $typeof(Counter).methods {
		$if 'cmd' in m.attributes {
			sum += c.$(m.name)()
			fns << Counter.$(m.name)
		}
	}
	assert sum == 83
	assert fns.len == 2
	assert fns[0](&c) == 41
	assert fns[1](&c) == 42
	fns.free()
	$for m in $typeof(Counter).methods {
		$if m.name == 'label' {
			assert c.$(m.name)('n=') == 'n=40'
		}
	}
}

fn test_methods_in_poly_fn() {
	c := Counter{n: 40}
	assert run_cmds(&c) == 166
}

fn test_enum_methods() {
	c := Color.green
	s := ''
	$for m in $typeof(Color).methods {
		s = '${s}${m.name}=${c.$(m.name)()}'@temp
	}
	assert s == 'is_red=false'
}

fn test_module_type_methods() {
	sw := time.new_stopwatch()
	assert method_names(&sw) == ' start restart stop pause elapsed'
}

fn test_method_is_pub() {
	public := ''
	private := ''
	$for m in $typeof(Gauge).methods {
		$if m.is_pub {
			public = '${public} ${m.name}'@temp
		} $else {
			private = '${private} ${m.name}'@temp
		}
	}
	assert public == ' read is_full'
	assert private == ' calibrate'
}

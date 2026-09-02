import os
import w.build

const c_tmp_dir = os.join_path(os.vtmp_dir(), 'w_gc_none_leak_1_test_files')

struct LeakTest {
	name       string
	source     string
	max_rss_kb int
}

// NOTE: max_rss_kb covers V internal and W VM implementation -leaks when `-gc none` is passed.
// (For example when W internal/builtin things are added. This grew ~3 MB then string interpolation and the `__str_concat` builtin were added)
// (tolerance covers V compile/runtime leaks/overhead and comptime allocations under `-gc none`)
// NOTE: measured peaks are ~43 MB, almost all of it is the compiler's own footprint.
// This "ceiling" should only ever come *down*. A rise means something started leaking, again...
const tolerance = 48

const c_tests = [
	LeakTest{
		name:       'empty_loop'
		max_rss_kb: tolerance * 1024
		source:     'fn main() {
	for i := 0; i < 800000; i = i + 1 {
	}
	println(1)
}
'
	},
	LeakTest{
		name:       'int_arithmetic'
		max_rss_kb: tolerance * 1024
		source:     'fn main() {
	sum := 0
	for i := 0; i < 800000; i = i + 1 {
		sum = sum + i
	}
	println(sum)
}
'
	},
	LeakTest{
		name:       'ffi_loop'
		max_rss_kb: tolerance * 1024
		source:     "libc :: \$system_library 'libc'

fn rand() int \$foreign libc
fn srand(seed u32) \$foreign libc

fn main() {
	srand(1)
	acc := 0
	for i := 0; i < 400000; i = i + 1 {
		r := rand()
		acc = acc + (r & 0xff)
	}
	println(acc)
}
"
	},
	LeakTest{
		name:       'addr_of_in_loop'
		max_rss_kb: (tolerance * 2) * 1024
		source:     'fn main() {
	acc := 0
	for i := 0; i < 200000; i = i + 1 {
		x :int: i
		y :int: i + 1
		px :: &x
		py :: &y
		acc = acc + *px + *py
	}
	println(acc)
}
'
	},
]

fn peak_vm_rss_kb(pid int) int {
	content := os.read_file('/proc/${pid}/status') or { return 0 }
	for line in content.split_into_lines() {
		if line.starts_with('VmRSS:') {
			parts := line.fields()
			if parts.len >= 2 {
				return parts[1].int()
			}
			return 0
		}
	}
	return 0
}

fn run_and_measure(w_bin string, w_file string) int {
	target := os.real_path(w_bin)
	mut p := os.new_process(w_bin)
	p.set_args(['run', w_file])
	p.set_redirect_stdio()
	p.run()
	mut peak := 0
	for p.is_alive() {
		exe := os.readlink('/proc/${p.pid}/exe') or { '' }
		if exe != target {
			continue
		}
		kb := peak_vm_rss_kb(p.pid)
		if kb > peak {
			peak = kb
		}
	}
	p.wait()
	p.close()
	return peak
}

fn test_gc_none_leak_thresholds() {
	$if !linux {
		return
	}

	os.mkdir_all(c_tmp_dir) or { panic(err) }

	w_bin := build.w(name: 'w_gc_none_leak_1_test', vflags: ['-gc none']) or { panic(err) }

	mut errs := []string{}
	for t in c_tests {
		w_file := os.join_path(c_tmp_dir, t.name + '.w')
		os.write_file(w_file, t.source) or {
			errs << '${t.name}: write failed: ${err}'
			continue
		}
		peak := run_and_measure(w_bin, w_file)
		if peak <= 0 {
			errs << '${t.name}: could not sample VmRSS'
			continue
		}
		if peak > t.max_rss_kb {
			errs << '${t.name}: peak VmRSS ${peak} KB > ceiling ${t.max_rss_kb} KB'
			continue
		}
		eprintln('[OK] `-gc none` ${t.name}: peak=${peak} KB (<= ${t.max_rss_kb} KB)')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} `-gc none` leak test(s) failed'
	}
}

// Usage: sndscan <bankfile> [blocksize] [from]
//        sndscan <bankfile> quiet [window] [threshold]
$import os
$import strings

fn signed(b []u8, p int) int {
	v :: int(b[p])
	return if v > 127 { v - 256 } else { v }
}

fn report_quiet(b []u8, from int, window int, thresh int) {
	println('quiet runs: window ${window}, mean |x| below ${thresh}')
	run_start := -1
	for p := from; p + window <= int(b.len); p += window {
		sum := 0
		for i := 0; i < window; i++ {
			v :: signed(b, p + i)
			sum = sum + if v < 0 { -v } else { v }
		}
		mean :: sum / window
		if mean <= thresh {
			if run_start < 0 {
				run_start = p
			}
		} else if run_start >= 0 {
			println('  ${run_start}..${p}  (${p - run_start} bytes, data offset ${run_start - 16})')
			run_start = -1
		}
	}
	if run_start >= 0 {
		println('  ${run_start}..${b.len}  (to the end, data offset ${run_start - 16})')
	}
}

fn report_spikes(b []u8, from int, thresh int, gap int) {
	println('spikes: |sample| over ${thresh}, runs joined when closer than ${gap} bytes')
	run_start := -1
	last := -1
	count := 0
	for p := from; p < int(b.len); p++ {
		v :: signed(b, p)
		mag :: if v < 0 { -v } else { v }
		if mag > thresh {
			if run_start < 0 {
				run_start = p
				count = 0
			} else if p - last > gap {
				println('  ${run_start}..${last + 1}  data ${run_start - 16}..${last + 1 - 16}  ${count} spikes')
				run_start = p
				count = 0
			}
			last = p
			count = count + 1
		}
	}
	if run_start >= 0 {
		println('  ${run_start}..${last + 1}  data ${run_start - 16}..${last + 1 - 16}  ${count} spikes')
	}
}

fn main() {
	args :: arguments()
	if args.len < 2 {
		eprintln('usage: sndscan <bankfile> [blocksize] [from]')
		eprintln('       sndscan <bankfile> quiet [window] [threshold]')
		eprintln('       sndscan <bankfile> spikes [threshold] [gap]')
		return
	}
	b :: os.read_bytes(args[1]) or {
		eprintln('sndscan: ${err.msg()}')
		return
	}
	if args.len > 2 && args[2] == 'spikes' {
		thresh := 60
		if args.len > 3 {
			thresh = args[3].int()
		}
		gap := 400
		if args.len > 4 {
			gap = args[4].int()
		}
		report_spikes(b, 16, thresh, gap)
		return
	}
	if args.len > 2 && args[2] == 'quiet' {
		window := 64
		if args.len > 3 {
			window = args[3].int()
		}
		thresh := 3
		if args.len > 4 {
			thresh = args[4].int()
		}
		report_quiet(b, 16, window, thresh)
		return
	}
	block := 256
	if args.len > 2 {
		block = args[2].int()
	}
	from := 16
	if args.len > 3 {
		from = args[3].int()
	}
	println('${args[1]}: ${b.len} bytes, blocks of ${block} from ${from}')
	println('offset      min   max   mean|x|  zeros')
	sb := strings.new_builder(64)
	for p := from; p < int(b.len); p += block {
		n := block
		if p + n > int(b.len) {
			n = int(b.len) - p
		}
		lo := 127
		hi := -128
		sum := 0
		zeros := 0
		for i := 0; i < n; i++ {
			v := int(b[p + i])
			if v > 127 {
				v = v - 256
			}
			if v < lo {
				lo = v
			}
			if v > hi {
				hi = v
			}
			sum = sum + if v < 0 { -v } else { v }
			if v == 0 {
				zeros = zeros + 1
			}
		}
		sb.clear()
		sb.write_string('${p}  ${lo}  ${hi}  ${sum / n}  ${zeros}/${n}')
		println(sb.clone())
	}
}

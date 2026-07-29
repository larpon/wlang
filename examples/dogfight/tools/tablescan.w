// Usage: tablescan <file> <limit> [width 2|4] [minrun]
$import encoding.binary
$import os
$import strings

fn rd(b []u8, p int, width int) int {
	if width == 2 {
		return int(binary.read_be_u16(b, p))
	}
	return int(binary.read_be_u32(b, p))
}

fn main() {
	args :: arguments()
	if args.len < 3 {
		eprintln('usage: tablescan <file> <limit> [width 2|4] [minrun]')
		return
	}
	b :: os.read_bytes(args[1]) or {
		eprintln('tablescan: ${err.msg()}')
		return
	}
	limit :: args[2].int()
	width := 4
	if args.len > 3 {
		width = args[3].int()
	}
	minrun := 4
	if args.len > 4 {
		minrun = args[4].int()
	}
	sb := strings.new_builder(128)
	p := 0
	for p + width * minrun <= int(b.len) {
		run := 1
		prev := rd(b, p, width)
		if prev < 0 || prev > limit {
			p = p + width
			continue
		}
		q := p + width
		for q + width <= int(b.len) {
			v :: rd(b, q, width)
			if v <= prev || v > limit {
				break
			}
			prev = v
			run = run + 1
			q = q + width
		}
		if run >= minrun {
			sb.clear()
			sb.write_string('${p}: ${run} values')
			for k := 0; k < run && k < 24; k++ {
				sb.write_string(' ${rd(b, p + k * width, width)}')
			}
			println(sb.clone())
			p = q
			continue
		}
		p = p + width
	}
}

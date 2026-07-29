// hexdump prints a classic 16 bytes per line hex and ASCII dump of a file.
// Usage: hexdump <file> [offset] [length]
$import os
$import strings

hex_digits :: '0123456789abcdef'

fn put_hex2(sb &strings.Builder, b u8) {
	sb.write_byte(hex_digits[int(b) >> 4])
	sb.write_byte(hex_digits[int(b) & 15])
}

fn put_hex8(sb &strings.Builder, v int) {
	for i := 7; i >= 0; i-- {
		sb.write_byte(hex_digits[(v >> (i * 4)) & 15])
	}
}

fn main() {
	args :: arguments()
	if args.len < 2 {
		eprintln('usage: hexdump <file> [offset] [length]')
		return
	}
	data :: os.read_bytes(args[1]) or {
		eprintln('hexdump: ${err.msg()}')
		return
	}
	start := 0
	if args.len > 2 {
		start = args[2].int()
	}
	count := int(data.len) - start
	if args.len > 3 {
		count = args[3].int()
	}
	if start < 0 {
		start = 0
	}
	if start + count > int(data.len) {
		count = int(data.len) - start
	}
	println('${args[1]}: ${data.len} bytes, showing ${count} from ${start}')
	sb := strings.new_builder(96)
	for row := start; row < start + count; row += 16 {
		sb.clear()
		put_hex8(&sb, row)
		sb.write_byte(u8(32))
		sb.write_byte(u8(32))
		for c := 0; c < 16; c++ {
			if row + c < start + count {
				put_hex2(&sb, data[row + c])
			} else {
				sb.write_byte(u8(32))
				sb.write_byte(u8(32))
			}
			sb.write_byte(u8(32))
			if c == 7 {
				sb.write_byte(u8(32))
			}
		}
		sb.write_byte(u8(124))
		for c := 0; c < 16; c++ {
			if row + c < start + count {
				b :: data[row + c]
				sb.write_byte(if b >= u8(32) && b < u8(127) { b } else { u8(46) })
			} else {
				sb.write_byte(u8(32))
			}
		}
		sb.write_byte(u8(124))
		println(sb.clone())
	}
}

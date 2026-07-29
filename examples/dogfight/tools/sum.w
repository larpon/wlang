// Usage: sum <file> [file...]
$import hash.crc
$import os
$import strings

hex_digits :: '0123456789abcdef'

fn hex8(v u32) string {
	sb := strings.new_builder(9)
	for i := 7; i >= 0; i-- {
		sb.write_byte(hex_digits[int((v >> u32(i * 4)) & u32(15))])
	}
	return sb.clone()
}

fn main() {
	args :: arguments()
	if args.len < 2 {
		eprintln('usage: sum <file> [file...]')
		return
	}
	for i := 1; i < int(args.len); i++ {
		b :: os.read_bytes(args[i]) or {
			eprintln('sum: ${args[i]}: ${err.msg()}')
			continue
		}
		println('${hex8(crc.crc32_bytes(b))}  ${b.len}  ${args[i]}')
	}
}

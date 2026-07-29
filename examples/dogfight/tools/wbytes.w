// wbytes prints a slice of a file as a W `[]u8` literal, 16 numbers per line.
// Usage: wbytes <file> <offset> <length>
$import os
$import strings

fn main() {
	args :: arguments()
	if args.len < 4 {
		eprintln('usage: wbytes <file> <offset> <length>')
		return
	}
	data :: os.read_bytes(args[1]) or {
		eprintln('wbytes: ${err.msg()}')
		return
	}
	from :: args[2].int()
	n :: args[3].int()
	hex :: '0123456789abcdef'
	sb := strings.new_builder(256)
	for i := 0; i < n; i++ {
		if i % 32 == 0 {
			if i > 0 {
				sb.write_string("',")
				println(sb.clone())
			}
			sb.clear()
			sb.write_string("\t\t'")
		}
		b :: data[from + i]
		sb.write_string('\\x')
		sb.write_byte(hex[int(b) >> 4])
		sb.write_byte(hex[int(b) & 15])
	}
	sb.write_string("',")
	println(sb.clone())
}

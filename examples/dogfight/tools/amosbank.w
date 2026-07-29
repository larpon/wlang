// Usage: amosbank <bankfile>
$import os
$import encoding.binary

fn main() {
	args :: arguments()
	if args.len < 2 {
		eprintln('usage: amosbank <bankfile>')
		return
	}
	b :: os.read_bytes(args[1]) or {
		eprintln('amosbank: ${err.msg()}')
		return
	}
	println('size ${b.len}  head ${int(binary.read_be_u32(b, 0))}  type ${int(binary.read_be_u16(b, 4))}')
	count :: int(binary.read_be_u16(b, 16))
	println('count ${count}')

	total := 0
	for i := 0; i < count; i++ {
		total = total + int(binary.read_be_u16(b, 20 + i * 8))
	}
	table_end :: 18 + count * 8
	println('table 18..${table_end}  sum of lengths ${total}')
	println('bank ${b.len} - sum ${total} = ${int(b.len) - total}')
	println('first 12 entries:')
	for i := 0; i < 12 && i < count; i++ {
		println('  ${i}: ${int(binary.read_be_u16(b, 20 + i * 8))}')
	}
}

// hunk print the layout of an Amiga exe / load file.
// Usage:
//  `hunk <file> [dump <index> <outfile>]`
//  `hunk <file> dump <index> <outfile>` write bytes of one hunk
$import os
$import encoding.binary

hunk_unit :: 0x3e7
hunk_name :: 0x3e8
hunk_code :: 0x3e9
hunk_data :: 0x3ea
hunk_bss :: 0x3eb
hunk_reloc32 :: 0x3ec
hunk_reloc16 :: 0x3ed
hunk_reloc8 :: 0x3ee
hunk_ext :: 0x3ef
hunk_symbol :: 0x3f0
hunk_debug :: 0x3f1
hunk_end :: 0x3f2
hunk_header :: 0x3f3
hunk_overlay :: 0x3f5
hunk_break :: 0x3f6
hunk_reloc32short :: 0x3fc

fn mem_name(size int) string {
	f :: (size >> 30) & 3
	if f == 1 {
		return 'chip'
	}
	if f == 2 {
		return 'fast'
	}
	return 'any '
}

fn type_name(t int) string {
	if t == hunk_code {
		return 'code'
	}
	if t == hunk_data {
		return 'data'
	}
	if t == hunk_bss {
		return 'bss '
	}
	return 'x${t}'
}

fn main() {
	args :: arguments()
	if args.len < 2 {
		eprintln('usage: hunk <file>                        list hunks')
		eprintln('       hunk <file> dump <index> <outfile> write one hunk out')
		eprintln('       hunk <file> reloc <index>          list pointers into hunk')
		return
	}
	data :: os.read_bytes(args[1]) or {
		eprintln('hunk: ${err.msg()}')
		return
	}
	want := -1
	outpath := ''
	show_reloc := false
	if args.len >= 5 && args[2] == 'dump' {
		want = args[3].int()
		outpath = args[4]
	} else if args.len >= 4 && args[2] == 'reloc' {
		want = args[3].int()
		show_reloc = true
	}
	if int(binary.read_be_u32(data, 0)) != hunk_header {
		eprintln('hunk: not a load file')
		return
	}
	p := 4
	// Skip library names
	for {
		n :: int(binary.read_be_u32(data, p))
		p = p + 4
		if n == 0 {
			break
		}
		p = p + n * 4
	}
	table_size :: int(binary.read_be_u32(data, p))
	first :: int(binary.read_be_u32(data, p + 4))
	last :: int(binary.read_be_u32(data, p + 8))
	p = p + 12
	println('hunks: ${table_size}  first ${first}  last ${last}')
	sizes := []int{}
	for i := 0; i <= last - first; i++ {
		sizes << int(binary.read_be_u32(data, p))
		p = p + 4
	}
	for i := 0; i < int(sizes.len); i++ {
		println('  declared ${i}: ${(sizes[i] & 0x3fffffff) * 4} bytes ${mem_name(sizes[i])}')
	}
	body_of := []int{len: 64}
	index := 0
	for p < int(data.len) {
		t :: int(binary.read_be_u32(data, p)) & 0x3fffffff
		if t == hunk_end {
			p = p + 4
			index = index + 1
			continue
		}
		if t == hunk_code || t == hunk_data {
			n :: int(binary.read_be_u32(data, p + 4)) & 0x3fffffff
			body :: p + 8
			body_of[index] = body
			println('hunk ${index}  ${type_name(t)}  file ${body}  ${n * 4} bytes')
			if index == want && outpath != '' {
				out := []u8{len: n * 4}
				for k := 0; k < n * 4; k++ {
					out[k] = data[body + k]
				}
				os.write_bytes(outpath, out) or {
					eprintln('hunk: ${err.msg()}')
					return
				}
				println('wrote ${out.len} bytes to ${outpath}')
			}
			p = body + n * 4
			continue
		}
		if t == hunk_bss {
			n :: int(binary.read_be_u32(data, p + 4)) & 0x3fffffff
			println('hunk ${index}  bss   ${n * 4} bytes')
			p = p + 8
			continue
		}
		if t == hunk_reloc32 {
			p = p + 4
			for {
				n :: int(binary.read_be_u32(data, p))
				if n == 0 {
					p = p + 4
					break
				}
				target :: int(binary.read_be_u32(data, p + 4))
				if show_reloc && target == want {
					// longword is an offset into the target hunk so these are every pointer the program has into it??
					println('  ${n} pointers from hunk ${index} into hunk ${target}:')
					for k := 0; k < n; k++ {
						at :: int(binary.read_be_u32(data, p + 8 + k * 4))
						println('    at ${at} -> offset ${int(binary.read_be_u32(data, body_of[index] + at))}')
					}
				}
				p = p + 8 + n * 4
			}
			continue
		}
		if t == hunk_reloc32short {
			p = p + 4
			for {
				n :: int(binary.read_be_u16(data, p))
				if n == 0 {
					p = p + 2
					break
				}
				p = p + 4 + n * 2
			}
			if (p & 3) != 0 {
				p = p + 2
			}
			continue
		}
		if t == hunk_symbol {
			p = p + 4
			for {
				n :: int(binary.read_be_u32(data, p))
				if n == 0 {
					p = p + 4
					break
				}
				p = p + 4 + n * 4 + 4
			}
			continue
		}
		if t == hunk_debug {
			n :: int(binary.read_be_u32(data, p + 4))
			p = p + 8 + n * 4
			continue
		}
		println('hunk ${index}  unhandled type ${t} at ${p}')
		return
	}
}

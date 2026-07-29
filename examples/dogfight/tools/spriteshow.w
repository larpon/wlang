// spriteshow prints one image of an AMOS bank as text, one character per pixel, to check the bitplane decoding by eye.
// Usage: spriteshow <bankfile> <index>
$import os
$import encoding.binary
$import strings

keys :: '.123456789abcdefghijklmnopqrstuv'

fn main() {
	args :: arguments()
	if args.len < 3 {
		eprintln('usage: spriteshow <bankfile> <index>')
		return
	}
	b :: os.read_bytes(args[1]) or {
		eprintln('spriteshow: ${err.msg()}')
		return
	}
	want :: args[2].int()
	count :: int(binary.read_be_u16(b, 16))
	total := 0
	lengths := []int{len: count}
	for i := 0; i < count; i++ {
		lengths[i] = int(binary.read_be_u16(b, 20 + i * 8))
		total = total + lengths[i]
	}
	p := int(b.len) - total
	for i := 0; i < want; i++ {
		p = p + lengths[i]
	}
	words :: int(binary.read_be_u16(b, p))
	h :: int(binary.read_be_u16(b, p + 2))
	depth :: int(binary.read_be_u16(b, p + 4))
	println('image ${want}: ${words * 16}x${h} depth ${depth} hot ${int(binary.read_be_u16(b, p + 6))},${int(binary.read_be_u16(b, p + 8))}')
	sb := strings.new_builder(words * 16 + 1)
	for y := 0; y < h; y++ {
		sb.clear()
		for wd := 0; wd < words; wd++ {
			for bit := 0; bit < 16; bit++ {
				v := 0
				for pl := 0; pl < depth; pl++ {
					unit :: if args.len > 3 && args[3] == 'plane' { (pl * h + y) * words } else { (y * depth + pl) * words }
					w :: int(binary.read_be_u16(b, p + 10 + unit * 2 + wd * 2))
					if (w & (1 << (15 - bit))) != 0 {
						v = v | (1 << pl)
					}
				}
				sb.write_byte(keys[v])
			}
		}
		println(sb.clone())
	}
}

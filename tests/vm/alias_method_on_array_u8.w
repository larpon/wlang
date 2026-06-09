alias Buf = []u8

fn (b Buf) total() int {
  return b.len
}

fn (b &Buf) write_byte(c u8) {
  b << c
}

sb :Buf: []u8{}
sb.write_byte(`A`)
sb.write_byte(`B`)
sb << `C`
assert sb.total() == 3

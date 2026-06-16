fn main() {
  assert u8(15).hex() == '0f'
  assert u8(255).hex() == 'ff'
  assert u8(0).hex() == '00'
  assert i8(15).hex() == '0f'
  assert u16(200).hex() == 'c8'
  assert u16(0).hex() == '0'
  assert i16(200).hex() == 'c8'
  assert u32(2).hex() == '2'
  assert int(200).hex() == 'c8'
  assert u64(2000).hex() == '7d0'
  assert i64(2021).hex() == '7e5'
  assert i64(-200).hex() == 'ffffffffffffff38'
  c :char: `A`
  assert c.str() == '65'
  assert c.hex() == '41'
  assert char(`Z`).hex() == '5a'
  assert char(` `).hex() == '20'
}

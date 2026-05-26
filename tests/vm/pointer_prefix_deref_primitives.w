$import mem

fn main() {
  // u8 (1 byte)
  buf_u8 := mem.c_malloc(1)
  buf_u8[0] = 0
  p_u8 := &u8(buf_u8)
  assert *p_u8 == u8(0)
  *p_u8 = u8(255)
  assert *p_u8 == u8(255)
  assert buf_u8[0] == u8(255)
  mem.c_free(buf_u8)

  // u16 (2 bytes)
  buf_u16 := mem.c_calloc(1, 2)
  p_u16 := &u16(buf_u16)
  assert *p_u16 == u16(0)
  *p_u16 = u16(40000)
  assert *p_u16 == u16(40000)
  mem.c_free(buf_u16)

  // i32 / int (4 bytes)
  buf_i32 := mem.c_calloc(1, 4)
  p_i32 := &i32(buf_i32)
  assert *p_i32 == i32(0)
  *p_i32 = i32(-12345)
  assert *p_i32 == i32(-12345)
  mem.c_free(buf_i32)

  // i64 (8 bytes)
  buf_i64 := mem.c_calloc(1, 8)
  p_i64 := &i64(buf_i64)
  assert *p_i64 == i64(0)
  *p_i64 = i64(9876543210)
  assert *p_i64 == i64(9876543210)
  mem.c_free(buf_i64)

  // f64 (8 bytes)
  buf_f64 := mem.c_calloc(1, 8)
  p_f64 := &f64(buf_f64)
  assert *p_f64 == f64(0)
  *p_f64 = 3.5
  assert *p_f64 == 3.5
  *p_f64 = *p_f64 * 2.0
  assert *p_f64 == 7.0
  mem.c_free(buf_f64)
}

// "upcast"
x :u8: 12
y :: i16(x)
assert y == i16(12)

z :: i32(666) + 1 - 1 * 1
assert z == i32(666)

// TODO: should be checked and decided, it is undefined behavior.
// How does V or Go handle these cases?
big :: i32(257)
small :: u8(big)
assert small == u8(1)

// TODO: Decide how we should handle this crap, right now this wraps around :(
sneg :: i16(-1)
as_u16 :: u16(sneg)
assert as_u16 == u16(65535)

// TODO: Decide how we should handle this crap, right now this wraps around :(
overflow := 258
wrapped :: u8(overflow)
assert wrapped == u8(2)

// float to int truncates toward zero
f :: f64(7) / f64(2)
assert f == 3.5
back :: i32(f)
assert back == i32(3)

// Same-typed arithmetic in a function preserves the parameter type.
fn double(n i32) i32 {
	return n + n
}
assert double(i32(21)) == i32(42)
// TODO: allow for inferring literal to arg type, check with V and Go:
// assert double(21) == i32(42)

max_u32 :: u32(4294967295)
assert max_u32 == u32(4294967295)

struct Point {
	x int
	y int
}

p :: &Point{x: 5, y: 6}
opaque :: &void(p)
back_to_point :: &Point(opaque)
assert back_to_point.x == 5
assert back_to_point.y == 6

// TODO: ... ouch ??!
as_u8_ptr :: &u8(p)
assert as_u8_ptr != nil

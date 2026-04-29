x :u8: 12
y :: i16(x)
assert y == i16(12)

// TODO: arithmetic between i32 and int currently returns int :(
z :: i32(666) + 1 - 1 * 1
assert z == 666

// TODO: should be checked and decided, it is undefined behavior.
// How does V or Go handle these cases?
big :: i32(257)
small :: u8(big)
assert small == u8(1)

// TODO: Decide how we should handle this crap, right now this wraps around :(
wrapped :: u8(258)
assert wrapped == u8(2)

f :: f64(7) / f64(2)
assert f == 3.5
back :: i32(f)
assert back == i32(3)

// TODO: should be i32(42)
fn double(n i32) i32 {
	return n + n
}
assert double(i32(21)) == 42

// TODO: fix this mess
sneg :: i16(-1)
as_u16 :: u16(sneg)
assert as_u16 == u16(65535)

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

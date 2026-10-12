// Primitive type cast: `<Type>(<expr>)`.
x :u8: 12
y :: i16(x)
z :: i32(666) + 1 - 1 * 1
small :: u8(258)
sneg :: i16(-1)
as_u16 :: u16(sneg)
nested :: u32(i16(7))

// Reference cast: `&Type(<expr>)`.
struct Pt {
	x int
}

p := &Pt{x: 1}
opaque :: &void(p)
back :: &Pt(opaque)
ptr_u8 :: &u8(p)

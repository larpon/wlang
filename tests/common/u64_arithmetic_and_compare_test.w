fn test_u64_arithmetic_and_compare() {
	a :u64: 1000
	assert a == u64(1000)
	assert a != u64(999)

	b :u64: 500
	sum :: a + b
	diff :: a - b
	prod :: a * 2
	quot :: a / b
	rem :: a % b
	assert sum == u64(1500)
	assert diff == u64(500)
	assert prod == u64(2000)
	assert quot == u64(2)
	assert rem == u64(0)

	above_i32 :u64: 2147483648
	tiny :u64: 100
	assert above_i32 > tiny
	assert tiny < above_i32
	assert above_i32 >= tiny
	assert tiny <= above_i32

	above_i64 :u64: 9223372036854775808
	below :u64: 1
	assert above_i64 > below
	assert below < above_i64

	umax :u64: 18446744073709551615
	umax_minus_one :u64: 18446744073709551614
	i64_max_as_u64 :u64: 9223372036854775807
	assert umax == u64(18446744073709551615)
	assert umax > umax_minus_one
	assert umax_minus_one < umax
	assert umax > i64_max_as_u64
	assert i64_max_as_u64 < umax
	assert umax != umax_minus_one

	big_a :u64: 5000000000
	big_b :u64: 3000000000
	assert big_a + big_b == u64(8000000000)
	assert big_a + big_b == 8000000000
	assert big_a - big_b == u64(2000000000)
	assert big_a - big_b == 2000000000
	assert big_a / big_b == u64(1)
	assert big_a / big_b == 1
	assert big_a % big_b == u64(2000000000)
	assert big_a % big_b == 2000000000

	bits_a :u64: 0xFFFF
	bits_b :u64: 0x00FF
	assert bits_a & bits_b == 0xFF
	assert bits_a | bits_b == 0xFFFF
	assert bits_a ^ bits_b == 0xFF00

	wide_a :: u64(0xFF_FF_FF_FF_FF_FF)
	wide_b := u64(0x00_FF_FF_FF_00_00)
	assert wide_a & wide_b == u64(0x00_FF_FF_FF_00_00)
	assert wide_a | wide_b == u64(0xFF_FF_FF_FF_FF_FF)
	assert wide_a ^ wide_b == u64(0xFF_00_00_00_FF_FF)
	assert ~u64(0) == u64(18446744073709551615)
	assert u64(1) << u64(40) == u64(1099511627776)
	assert u64(0xFF_00_00_00_00_00) >> u64(32) == u64(0xFF00)

	c :u64: 100
	assert c + 50 == u64(150)
	assert c - 50 == u64(50)
	assert c * 2 == u64(200)
	assert c / 4 == u64(25)
	assert c > 50
	assert c < 200
	assert c == 100

	si :i64: 5
	sj :i64: 3
	assert si + sj == i64(8)
	assert si > sj
	assert si == i64(5)
}

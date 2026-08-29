$import encoding.hex

fn test_decode() ! {
	assert hex.decode('')! == []u8{}
	assert hex.decode('0')! == [u8(0x0)]
	assert hex.decode('f')! == [u8(0xf)]
	assert hex.decode('0f')! == [u8(0x0f)]
	assert hex.decode('ff')! == [u8(0xff)]
	assert hex.decode('123')! == [u8(0x1), 0x23]
	assert hex.decode('1234')! == [u8(0x12), 0x34]
	assert hex.decode('12345')! == [u8(0x1), 0x23, 0x45]
	assert hex.decode('0123456789abcdef')! == [u8(0x01), 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef]
	assert hex.decode('123456789ABCDEF')! == [u8(0x01), 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef]
}

fn expect_decode_fail(s string) {
	failed := false
	x :: hex.decode(s) or {
		failed = true
		[]u8{}
	}
	if !failed {
		panic('expected decode to fail, got ${x}')
	}
}

fn test_decode_fails() {
	expect_decode_fail('foo')
	expect_decode_fail('g')
	expect_decode_fail('000000000g')
	expect_decode_fail('_')
	expect_decode_fail('!')
}

fn test_encode() ! {
	assert hex.encode(hex.decode('')!) == ''
	assert hex.encode(hex.decode('0')!) == '00'
	assert hex.encode(hex.decode('f')!) == '0f'
	assert hex.encode(hex.decode('0f')!) == '0f'
	assert hex.encode(hex.decode('ff')!) == 'ff'
	assert hex.encode(hex.decode('123')!) == '0123'
	assert hex.encode(hex.decode('1234')!) == '1234'
	assert hex.encode(hex.decode('12345')!) == '012345'
	assert hex.encode(hex.decode('abcdef')!) == 'abcdef'
	assert hex.encode(hex.decode('ABCDEF')!) == 'abcdef'
}

fn test_decode_0x() ! {
	assert hex.decode('0x')! == []u8{}
	assert hex.decode('0x0')! == [u8(0x0)]
	assert hex.decode('0X1234')! == [u8(0x12), 0x34]
	assert hex.decode('0x12345')! == [u8(0x1), 0x23, 0x45]
	assert hex.decode('0x0123456789abcdef')! == [u8(0x01), 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef]
	assert hex.decode('0X123456789ABCDEF')! == [u8(0x01), 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef]
}

// TODO: turn into a W _test.w
fn main() {
	test_decode() or { panic(err.msg()) }
	test_decode_fails()
	test_encode() or { panic(err.msg()) }
	test_decode_0x() or { panic(err.msg()) }
}

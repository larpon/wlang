a :rune: 65 // 'A' - fits in 1 byte
assert a.length_in_bytes() == 1

b :rune: 0x80 // first 2-byte code point
assert b.length_in_bytes() == 2

c :rune: 0x800 // 'ࠀ' - first 3-byte code point
assert c.length_in_bytes() == 3

d :rune: 0x10000 // '𐀀' - first 4-byte code point
assert d.length_in_bytes() == 4

e :rune: 0xD800 // (invalid)
assert e.length_in_bytes() == -1

f :rune: 0x110000 // beyond 0x10FFFF (invalid)
assert f.length_in_bytes() == -1

la :rune: `A` // U+0041 ASCII, 1 byte
assert la.length_in_bytes() == 1

lb :rune: `é` // U+00E9 Latin-1 supplement, 2 bytes
assert lb.length_in_bytes() == 2

lc :rune: `あ` // U+3042 Hiragana, 3 bytes
assert lc.length_in_bytes() == 3

ld :rune: `🎉` // U+1F389 emoji, 4 bytes
assert ld.length_in_bytes() == 4

// no `:rune:` hint
ia :: `A`
assert ia.length_in_bytes() == 1

ib :: `é`
assert ib.length_in_bytes() == 2

ic :: `あ`
assert ic.length_in_bytes() == 3

id :: `🎉`
assert id.length_in_bytes() == 4

assert `A`.length_in_bytes() == 1
assert `é`.length_in_bytes() == 2
assert `あ`.length_in_bytes() == 3
assert `🎉`.length_in_bytes() == 4

ca :: u32(65)
assert rune(ca).length_in_bytes() == 1
assert rune(u32(0x800)).length_in_bytes() == 3

cr := rune(ca)
assert cr.length_in_bytes() == 1

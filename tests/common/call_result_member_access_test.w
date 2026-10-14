$import mem

struct Pt {
	x int
}

fn (p &Pt) doubled() int {
	return p.x * 2
}

fn get_pt() Pt {
	return Pt{
		x: 3
	}
}

fn get_rune() rune {
	return `€`
}

fn get_str(al mem.Allocator) string {
	return 'hello'@(al)
}

fn get_ints(al mem.Allocator) []int {
	return []int{len: 3, init: 7, @allocator: al}
}

fn test_call_result_member_access() {
	arena := mem.make_arena(cap: 65536)
	al :: arena.allocator()

	assert get_pt().doubled() == 6
	assert get_rune().str(al) == '€'
	assert get_str(al).to_upper(al) == 'HELLO'
	assert get_ints(al).len == 3

	arena.free()
	assert arena.base == nil
}

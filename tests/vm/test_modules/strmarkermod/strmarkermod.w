$import mem

$load './tables.w'

pub fn msg(n int, a mem.Allocator) string {
	return 'value ${n}'@(a)
}

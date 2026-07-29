// find prints every offset in a file where an ASCII *needle* occurs in *haystack*.
// Usage: find <haystack_file> <needle> [more needles...]
$import os

fn index_all(data []u8, needle string) {
	n :: int(needle.len)
	if n == 0 {
		return
	}
	hits := 0
	for i := 0; i + n <= int(data.len); i++ {
		hit := true
		for k := 0; k < n; k++ {
			if data[i + k] != needle[k] {
				hit = false
				break
			}
		}
		if hit {
			println('${needle}  @ ${i}')
			hits = hits + 1
		}
	}
	if hits == 0 {
		println('${needle}  not found')
	}
}

fn main() {
	args :: arguments()
	if args.len < 3 {
		eprintln('usage: find <haystack_file> <needle> [needle...]')
		return
	}
	data :: os.read_bytes(args[1]) or {
		eprintln('find: ${err.msg()}')
		return
	}
	for i := 2; i < int(args.len); i++ {
		index_all(data, args[i])
	}
}

$if @d.pick {
	$if @d.pick == 'a' {
		fn who() string {
			return 'a'
		}

		struct Tag {
			v int
		}

		fn (t &Tag) label() string {
			return 'tag a'
		}

		limit :: 1

		enum Pick {
			one
			two
		}

		alias Count = int
	} $else {

		fn who() string {
			return 'b'
		}

		struct Tag {
			v int
		}

		fn (t &Tag) label() string {
			return 'tag b'
		}

		limit :: 2

		enum Pick {
			one
			two
		}

		alias Count = int
	}
} $else {

	fn who() string {
		return 'off'
	}

	struct Tag {
		v int
	}

	fn (t &Tag) label() string {
		return 'tag off'
	}

	limit :: 0

	enum Pick {
		one
		two
	}

	alias Count = int
}

$if true {
	$if true {
		$if true {
			fn deep() string {
				return 'three levels'
			}
		}
	}
}

fn test_compile_time_if_nested_decls() {
	println(who())
	t :: Tag{v: limit}
	println(t.label())
	println(t.v)
	p :: Pick.two
	println(p)
	c :Count: 3
	println(c)
	println(deep())
}

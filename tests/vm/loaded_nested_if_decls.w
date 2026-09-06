$if @d.pick {
	$if @d.pick == 'a' {
		fn loaded_who() string {
			return 'loaded a'
		}

		struct Loaded {
			v int
		}

		fn (l &Loaded) show() string {
			return 'loaded item a'
		}
	} $else {
		fn loaded_who() string {
			return 'loaded b'
		}

		struct Loaded {
			v int
		}

		fn (l &Loaded) show() string {
			return 'loaded item b'
		}
	}
} $else {
	fn loaded_who() string {
		return 'loaded off'
	}

	struct Loaded {
		v int
	}

	fn (l &Loaded) show() string {
		return 'loaded item off'
	}
}

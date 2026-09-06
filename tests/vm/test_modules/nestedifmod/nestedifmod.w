$if @d.pick {
	$if @d.pick == 'a' {
		pub fn name() string {
			return 'mod a'
		}

		pub struct Item {
			v int
		}

		pub fn (i &Item) show() string {
			return 'item a'
		}
	} $else {
		pub fn name() string {
			return 'mod b'
		}

		pub struct Item {
			v int
		}

		pub fn (i &Item) show() string {
			return 'item b'
		}
	}
} $else {
	pub fn name() string {
		return 'mod off'
	}

	pub struct Item {
		v int
	}

	pub fn (i &Item) show() string {
		return 'item off'
	}
}

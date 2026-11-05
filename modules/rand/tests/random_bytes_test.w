$import encoding.hex
$import rand

$test {
	compare: false // prints random counts
}

// prefix returns `s#[0..n]`.
fn prefix(s string, n int) string {
	return s.substr(0, if int(s.len) < n { int(s.len) } else { n })
}

fn test_rand_bytes() ! {
	randoms := []string{}
	for i in 0..100 {
		x :: hex.encode(rand.bytes(i)!)
		if x.len > 0 {
			randoms << x
		}
		assert x.len == i * 2
	}
	differences := 0
	for idx in 1..randoms.len {
		start :: prefix(randoms[idx], 8)
		prev_start :: prefix(randoms[idx - 1], 8)
		if start != prev_start {
			differences++
		}
	}
	assert differences > 95 // normally around 98
	eprintln('differences: ${differences}')
}

fn test_prng_rand_bytes() ! {
	randoms := []string{}
	rng := rand.get_current_rng()
	for i in 0..100 {
		x :: hex.encode(rng.bytes(i)!)
		if x.len > 0 {
			randoms << x
		}
		assert x.len == i * 2
	}
	differences := 0
	for idx in 1..randoms.len {
		start :: prefix(randoms[idx], 8)
		prev_start :: prefix(randoms[idx - 1], 8)
		if start != prev_start {
			differences++
		}
	}
	assert differences > 95 // normally around 98
	eprintln('differences: ${differences}')
}

fn test_rand_read() {
	max :: 50
	a := []u8{len: max}
	differences := 0
	for j in 1..max {
		start :: '00'.repeat(j)
		for k in j + 1..max {
			end :: '00'.repeat(max - k)
			middle :: '00'.repeat(k - j)
			// eprintln('> j: ${j} | k: ${k} | start: ${start} | middle: ${middle} | end: ${end}')
			for i in 0..max {
				a[i] = 0
			}
			assert hex.encode(a.slice_view(j, k)) == middle
			for i in 0..10 {
				rand.read(a.slice_view(j, k))
				// dump(a.hex())
				assert hex.encode(a.slice_view(0, j)) == start
				assert hex.encode(a.slice_view(k, a.len)) == end
				if hex.encode(a.slice_view(j, k)) != middle {
					differences++
				}
			}
		}
	}
	eprintln('differences: ${differences}')
	assert differences > 11700 // normally around 11758
}

fn test_prng_rand_read() {
	max :: 50
	a := []u8{len: max}
	differences := 0
	rng := rand.get_current_rng()
	for j in 1..max {
		start :: '00'.repeat(j)
		for k in j + 1..max {
			end :: '00'.repeat(max - k)
			middle :: '00'.repeat(k - j)
			// eprintln('> j: ${j} | k: ${k} | start: ${start} | middle: ${middle} | end: ${end}')
			for i in 0..max {
				a[i] = 0
			}
			assert hex.encode(a.slice_view(j, k)) == middle
			for i in 0..10 {
				rng.read(a.slice_view(j, k))
				// dump(a.hex())
				assert hex.encode(a.slice_view(0, j)) == start
				assert hex.encode(a.slice_view(k, a.len)) == end
				if hex.encode(a.slice_view(j, k)) != middle {
					differences++
				}
			}
		}
	}
	eprintln('differences: ${differences}')
	assert differences > 11700 // normally around 11758
}

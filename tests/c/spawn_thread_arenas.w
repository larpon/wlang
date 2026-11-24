// This is for testing that spawned threads get their own `context.temp_allocator`/`context.error_allocator` arena
// It is a bit hacky since all this will not work for user provided allocators / fields on the `context` - OTOH temp and
// error allocators are an integrated part of W so... yeah...
$import async

c_per_thread :: 2000

fn grab(out &[]u64, mu async.Mutex, wg async.WaitGroup, seen &int) {
	for _ in 0..c_per_thread {
		p :: context.error_allocator.alloc(u64(64))
		q :: context.temp_allocator.alloc(u64(64))
		mu.lock()
		out[*seen] = u64(p)
		out[*seen + 1] = u64(q)
		*seen = *seen + 2
		mu.unlock()
	}
	wg.done()
}

fn label(i int) string {
	return 'thread ${i}'@temp
}

fn churn() {
	for _ in 0..c_per_thread {
		_ := context.temp_allocator.alloc(u64(256))
	}
}

fn test_threads_never_share_arena_memory() {
	n :: 4
	slots := []u64{len: 2 * n * c_per_thread}
	seen := 0
	mu := async.make_mutex()
	wg := async.make_waitgroup()
	wg.add(i64(n))
	for _ in 0..n {
		spawn grab(&slots, mu, wg, &seen)
	}
	wg.wait()
	assert seen == slots.len

	dupes := 0
	for i in 0..seen {
		for j in i + 1..seen {
			if slots[i] == slots[j] {
				dupes++
				break
			}
		}
	}
	assert dupes == 0
	mu.destroy()
	wg.destroy()
	slots.free()
}

fn test_thread_arena_memory_outlives_the_thread() {
	a := spawn label(1)
	b := spawn label(2)
	la :: a.wait()
	lb :: b.wait()
	c := spawn churn()
	c.wait()
	assert la == 'thread 1'
	assert lb == 'thread 2'
}

fn main() {
	test_threads_never_share_arena_memory()
	test_thread_arena_memory_outlives_the_thread()
}

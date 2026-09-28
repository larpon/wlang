// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import async
$import time

// NOTE: this example will currently behave differently between W's backends (VM, C)
// the VM currently has no proper OS / thread support

c_workers :: 4

fn sum_range(id int, from int, to int) i64 {
	total := i64(0)
	for i in from..to {
		total = total + i64(i)
	}
	time.sleep(time.millisecond * 20)
	// `context.temp_allocator` is shared by all threads, so a thread allocates via the (thread safe)
	// `context.@allocator` instead, and frees the line after printing it
	line := '  worker ${id} summed ${from}..${to} on thread ${async.thread_id()}'
	println(line)
	context.@allocator.free(line.str)
	return total
}

fn shared_state(m async.Mutex, wg async.WaitGroup, cell &i64, add i64) {
	m.lock()
	*cell = *cell + add
	m.unlock()
	wg.done()
}

fn main() {
	println('main thread ${async.thread_id()}, ${async.nr_cpus()} cpus'@temp)

	// `spawn` single call and wait for its value
	one := spawn sum_range(0, 1, 1001)
	println('one = ${one.wait()}'@temp)

	// `spawn` multiple worker threads (`[]thread T` + `.wait()`)
	sw := time.new_stopwatch()
	threads := []thread i64{}
	defer {
		threads.free()
	}
	for id in 0..c_workers {
		from :: id * 1000 + 1
		threads << spawn sum_range(id, from, from + 1000)
	}
	sums := threads.wait() // `wait` returns a new array of the results
	defer {
		sums.free()
	}
	elapsed := sw.elapsed()

	total := i64(0)
	for s in sums {
		total = total + s
	}
	println('total = ${total} in ${elapsed.milliseconds()}ms'@temp)
	println('(${c_workers} workers x 20ms of sleep)'@temp)

	m := async.make_mutex()
	wg := async.make_waitgroup()
	shared := i64(0)

	wg.add(i64(c_workers))
	for id in 0..c_workers {
		spawn shared_state(m, wg, &shared, i64(id + 1))
	}
	wg.wait()
	println('shared_state = ${shared} (expected 10)'@temp)

	m.destroy()
	wg.destroy()
}

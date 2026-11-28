libc :: $system_library 'libc'
$c libc {
	#include <signal.h>
	#include <stdlib.h>
}

fn c_signal(sig int, handler &void) &void $foreign libc 'signal'

fn c_raise(sig int) int $foreign libc 'raise'

fn c_qsort(base &void, n usize, size usize, compare &void) $foreign libc 'qsort'

c_sigterm :: 15

seen_signal := 0
compares := 0

fn on_signal(sig int) {
	seen_signal = sig
}

fn compare_desc(a &int, b &int) int {
	compares++
	return *b - *a
}

fn compare_by_len(a &string, b &string) int {
	sa :: '${*a}!'@temp
	sb :: '${*b}!'@temp
	return int(sa.len) - int(sb.len)
}

fn test_signal_handler_gets_its_argument() {
	c_signal(c_sigterm, &void(on_signal))
	c_raise(c_sigterm)
	assert seen_signal == c_sigterm
}

fn test_qsort_comparator_gets_pointers() {
	xs := [5]int{3, 1, 4, 1, 5}
	c_qsort(&xs[0], 5, $sizeof(int), &void(compare_desc))
	assert compares > 0
	assert xs[0] == 5
	assert xs[1] == 4
	assert xs[2] == 3
	assert xs[3] == 1
	assert xs[4] == 1
}

fn test_callback_uses_context() {
	words := [3]string{'three', 'a', 'to'}
	c_qsort(&words[0], 3, $sizeof(string), &void(compare_by_len))
	assert words[0] == 'a'
	assert words[1] == 'to'
	assert words[2] == 'three'
}

struct Counter {
	n int
}

fn (c &Counter) compare_desc(a &int, b &int) int {
	c.n++
	return *b - *a
}

fn (c &Counter) add(amount int) int {
	c.n += amount
	return c.n
}

@[c_abi]
alias CounterAddFn = fn (counter &void, amount int) int

fn add_via_method_callback.<$T>(counter &$T, amount int) int {
	add := CounterAddFn(&void(T.add))
	return add(&void(counter), amount)
}

fn test_method_value_callback_gets_its_receiver() {
	counter := Counter{}
	add := CounterAddFn(&void(Counter.add))
	assert add(&void(&counter), 3) == 3
	assert add(&void(&counter), 4) == 7
	assert counter.n == 7
}

fn test_method_value_callback_of_a_poly_fn() {
	counter := Counter{}
	assert add_via_method_callback(&counter, 5) == 5
	assert counter.n == 5
}

enum StepResult {
	running
	done
}

fn (c &Counter) step(limit int) StepResult {
	c.n++
	return if c.n >= limit { .done } else { .running }
}

@[c_abi]
alias CounterStepFn = fn (counter &void, limit int) StepResult

fn test_method_value_callback_returns_an_enum() {
	counter := Counter{}
	step := CounterStepFn(&void(Counter.step))
	result := StepResult.running
	for result == .running {
		result = step(&void(&counter), 4)
	}
	assert counter.n == 4
	assert result == .done
}

@[export: 'w_test_export_add']
fn add(x int, y int) int {
	return x + y
}

@[export: 'w_test_export_greeting_len']
fn greeting_len(n int) int {
	greeting := 'hello ${n}'@temp
	return int(greeting.len)
}

@[export: 'w_test_export_heap_sum']
fn heap_sum(n int) int {
	values := []int{}
	for i in 0..n {
		values << i
	}
	defer {
		values.free()
	}
	sum := 0
	for value in values {
		sum += value
	}
	return sum
}

struct Counter {
	count int
}

@[export: 'w_test_export_counter_add']
fn (c &Counter) add(amount int) int {
	c.count += amount
	return c.count
}

fn exported_add(x int, y int) int $foreign libc 'w_test_export_add'
fn exported_greeting_len(n int) int $foreign libc 'w_test_export_greeting_len'
fn exported_heap_sum(n int) int $foreign libc 'w_test_export_heap_sum'
fn exported_counter_add(c &Counter, amount int) int $foreign libc 'w_test_export_counter_add'

fn main() {
	assert exported_add(2, 3) == 5
	assert exported_greeting_len(42) == 8
	assert exported_heap_sum(5) == 10
	counter := Counter{}
	assert exported_counter_add(&counter, 2) == 2
	assert exported_counter_add(&counter, 3) == 5
	assert counter.count == 5
	println('ok')
}

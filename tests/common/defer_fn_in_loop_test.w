$import mem.leak

fn loop_local(log &[]string) {
	for i in 0..3 {
		x := i * 10
		defer(fn) {
			log << 'x=${x}'
		}
	}
	log << 'end'
}

fn loop_var(log &[]string) {
	for i in 0..3 {
		defer(fn) {
			log << 'i=${i}'
		}
	}
	log << 'end'
}

fn no_captures(log &[]string) {
	for _ in 0..3 {
		defer(fn) {
			log << 'run'
		}
	}
	log << 'end'
}

fn fn_local_reads_final_value(log &[]string) {
	n := 0
	for i in 0..3 {
		n = i
		defer(fn) {
			log << 'n=${n}'
		}
	}
	n = 99
	log << 'end'
}

fn if_local(log &[]string, take bool) {
	if take {
		s :: 'taken'
		defer(fn) {
			log << s
		}
	}
	log << 'end'
}

fn early_return(log &[]string) int {
	for i in 0..5 {
		defer(fn) {
			log << 'i=${i}'
		}
		if i == 2 {
			return i
		}
	}
	return -1
}

fn nested_loops(log &[]string) {
	for i in 0..2 {
		for j in 0..2 {
			defer(fn) {
				log << '${i}${j}'
			}
		}
	}
	log << 'end'
}

fn returned_value(log &[]string) int {
	for i in 1..3 {
		defer(fn) {
			log << 'r=${$returned} i=${i}'
		}
	}
	return 42
}

fn changed_after_defer(log &[]string) {
	for i in 0..3 {
		x := i
		defer(fn) {
			log << 'x=${x}'
		}
		x = i * 100
	}
	log << 'end'
}

fn changed_then_continue(log &[]string) {
	for i in 0..3 {
		x := i
		defer(fn) {
			log << 'x=${x}'
		}
		x = 10 + i
		if i == 1 {
			continue
		}
		x = 20 + i
	}
}

fn changed_then_return(log &[]string) {
	for i in 0..3 {
		x := i
		defer(fn) {
			log << 'x=${x}'
		}
		x = 50 + i
		if i == 1 {
			return
		}
	}
}

fn inner_loop_reads_outer_local(log &[]string) {
	for i in 0..2 {
		x := i
		for j in 0..2 {
			defer(fn) {
				log << '${x}${j}'
			}
		}
		x = i + 5
	}
}

fn many_runs(total &[]int) {
	for i in 0..100 {
		x :: i * 10
		defer(fn) {
			total[0] += x
		}
	}
}

fn test_defer_fn_run_values_are_freed() {
	la := leak.make_allocator()
	total := [0]
	push_context {
		context.@allocator = la.allocator()
		many_runs(&total)
	}
	assert total[0] == 49500
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_defer_fn_reads_value_at_end_of_scope() {
	log := []string{}
	changed_after_defer(&log)
	assert log == ['end', 'x=200', 'x=100', 'x=0']
}

fn test_defer_fn_reads_value_at_continue() {
	log := []string{}
	changed_then_continue(&log)
	assert log == ['x=22', 'x=11', 'x=20']
}

fn test_defer_fn_reads_value_at_return() {
	log := []string{}
	changed_then_return(&log)
	assert log == ['x=51', 'x=50']
}

fn test_defer_fn_inner_loop_reads_outer_local() {
	log := []string{}
	inner_loop_reads_outer_local(&log)
	assert log == ['61', '60', '51', '50']
}

fn test_defer_fn_loop_local() {
	log := []string{}
	loop_local(&log)
	assert log == ['end', 'x=20', 'x=10', 'x=0']
}

fn test_defer_fn_loop_var() {
	log := []string{}
	loop_var(&log)
	assert log == ['end', 'i=2', 'i=1', 'i=0']
}

fn test_defer_fn_no_captures() {
	log := []string{}
	no_captures(&log)
	assert log == ['end', 'run', 'run', 'run']
}

fn test_defer_fn_fn_local_reads_final_value() {
	log := []string{}
	fn_local_reads_final_value(&log)
	assert log == ['end', 'n=99', 'n=99', 'n=99']
}

fn test_defer_fn_if_local() {
	log := []string{}
	if_local(&log, true)
	assert log == ['end', 'taken']
	not_taken := []string{}
	if_local(&not_taken, false)
	assert not_taken == ['end']
}

fn test_defer_fn_early_return() {
	log := []string{}
	assert early_return(&log) == 2
	assert log == ['i=2', 'i=1', 'i=0']
}

fn test_defer_fn_nested_loops() {
	log := []string{}
	nested_loops(&log)
	assert log == ['end', '11', '10', '01', '00']
}

fn test_defer_fn_returned_value() {
	log := []string{}
	assert returned_value(&log) == 42
	assert log == ['r=42 i=2', 'r=42 i=1']
}

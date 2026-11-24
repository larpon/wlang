fn with_continue(log &[]string) {
	for i in 0..3 {
		defer {
			log << 'deferred ${i}'
		}
		if i == 1 {
			continue
		}
		log << 'body ${i}'
	}
}

fn with_break(log &[]string) {
	for i in 0..3 {
		defer {
			log << 'deferred ${i}'
		}
		if i == 1 {
			break
		}
		log << 'body ${i}'
	}
	log << 'end'
}

fn nested_block(log &[]string) {
	for i in 0..2 {
		defer {
			log << 'outer ${i}'
		}
		{
			defer {
				log << 'inner ${i}'
			}
			if i == 0 {
				continue
			}
			log << 'body ${i}'
		}
	}
}

fn labeled(log &[]string) {
	outer: for i in 0..2 {
		defer {
			log << 'i ${i}'
		}
		for j in 0..2 {
			defer {
				log << 'j ${j}'
			}
			if j == 1 {
				continue outer
			}
			log << 'body ${i}${j}'
		}
	}
	log << 'end'
}

fn test_continue_runs_defer() {
	log := []string{}
	with_continue(&log)
	assert log == ['body 0', 'deferred 0', 'deferred 1', 'body 2', 'deferred 2']
}

fn test_break_runs_defer() {
	log := []string{}
	with_break(&log)
	assert log == ['body 0', 'deferred 0', 'deferred 1', 'end']
}

fn test_continue_runs_defers_of_nested_block() {
	log := []string{}
	nested_block(&log)
	assert log == ['inner 0', 'outer 0', 'body 1', 'inner 1', 'outer 1']
}

fn test_labeled_continue_runs_defers_of_both_loops() {
	log := []string{}
	labeled(&log)
	assert log == ['body 00', 'j 0', 'j 1', 'i 0', 'body 10', 'j 0', 'j 1', 'i 1', 'end']
}

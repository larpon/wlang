$import flag

struct RunnerOption {
	test_runner string = 'normal'
}

pub fn runner(args []string) string {
	mapped := flag.to_struct.<RunnerOption>(args, skip: 1, mode: .relaxed) or { return 'err' }
	return mapped.res.test_runner
}

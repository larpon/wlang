// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import runtime

@[params]
pub struct Config {
	jobs      int // parallel jobs / `runtime.w_jobs()` if `0`
	allocator mem.Allocator
}

struct Session {
	cmds    []string
	results []os.Result // NOTE: output via `context.temp_allocator` of each worker
}

fn worker(s &Session, todo chan int, done chan int) {
	wjobsverbose_env :: os.getenv('W_JOBS_VERBOSE', context.temp_allocator) or { ''.clone(context.temp_allocator) }
	for {
		i :: <-todo or { -1 }
		if i < 0 {
			break
		}
		if wjobsverbose_env != '' {
			eprintln('[INFO] running `${s.cmds[i]}`'@temp)
		}
		s.results[i] = os.execute(s.cmds[i], context.temp_allocator)
		done <- i
	}
}

// execute runs every command in `cmds` via `os.execute` and returns the results in the order of `cmds`.
// *output* of the results is allocated via `config.allocator`.
pub fn execute(cmds []string, config Config) []os.Result {
	a :: __pick_allocator(config.allocator, context.@allocator)
	s := Session{
		cmds:    cmds
		results: []os.Result{len: cmds.len, @allocator: a}
	}
	todo := chan int{cap: cmds.len}
	done := chan int{cap: cmds.len}
	for i in 0..cmds.len {
		todo <- i
	}
	todo.close()
	n :: if config.jobs > 0 { config.jobs } else { runtime.w_jobs() }
	for _ in 0..n {
		spawn worker(&s, todo, done)
	}
	results := []os.Result{len: cmds.len, @allocator: a}
	for _ in 0..cmds.len {
		i :: <-done
		res := s.results[i]
		results[i] = os.Result{
			exit_code: res.exit_code
			output:    res.output.clone(a)
		}
	}
	s.results.free()
	return results
}

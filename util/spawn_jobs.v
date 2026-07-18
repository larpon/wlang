// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module util

import os

const c_spawn_tag_env = 'W_UTIL_SPAWN_TAG'
const c_spawn_payload_env = 'W_UTIL_SPAWN_PAYLOAD'
const c_spawn_out_env = 'W_UTIL_SPAWN_OUT'

struct SpawnResult {
	idx int
	out string
}

pub fn spawn_jobs(payloads []string, parallel int, tag string, work fn (string) string) ?[]string {
	if child_tag := os.getenv_opt(c_spawn_tag_env) {
		if child_tag == tag {
			out := work(os.getenv(c_spawn_payload_env))
			os.write_file(os.getenv(c_spawn_out_env), out) or {}
			exit(0)
		}
		return none
	}
	exe := os.executable()
	jobs_ch := chan int{cap: payloads.len}
	results_ch := chan SpawnResult{cap: payloads.len}
	num_workers := if payloads.len < parallel { payloads.len } else { parallel }
	mut threads := []thread{}
	for _ in 0 .. num_workers {
		threads << spawn spawn_worker(exe, tag, payloads, jobs_ch, results_ch)
	}
	for i in 0 .. payloads.len {
		jobs_ch <- i
	}
	jobs_ch.close()
	mut results := []string{len: payloads.len, init: ''}
	for _ in 0 .. payloads.len {
		r := <-results_ch
		results[r.idx] = r.out
	}
	threads.wait()
	return results
}

fn spawn_worker(exe string, tag string, payloads []string, jobs_ch chan int, results_ch chan SpawnResult) {
	for {
		idx := <-jobs_ch or { break }
		out_file := os.join_path(os.temp_dir(), 'wspawn_${tag}_${os.getpid()}_${idx}.txt')
		os.rm(out_file) or {}
		mut env := os.environ()
		env[c_spawn_tag_env] = tag
		env[c_spawn_payload_env] = payloads[idx]
		env[c_spawn_out_env] = out_file
		mut p := os.new_process(exe)
		p.set_environment(env)
		p.wait()
		p.close()
		results_ch <- SpawnResult{idx, os.read_file(out_file) or { '' }}
		os.rm(out_file) or {}
	}
}

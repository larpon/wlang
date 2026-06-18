// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module util

import os

// fork_jobs runs `total` jobs in their own forked child process.
// Used so the OS reclaims the child's memory at exit.
// Test suites that leak under `-gc none` (can) use this to keep peak memory down.
//
// `fork` is POSIX only so this panics on Windows.
pub fn fork_jobs(total int, parallel int, tag string, work fn (int) string) []string {
	$if windows {
		panic('util.fork_jobs: process forking is not available on Windows')
	} $else {
		mut results := []string{len: total, init: ''}
		mut pid_to_idx := map[int]int{}
		mut next := 0
		mut done := 0
		for done < total {
			for pid_to_idx.len < parallel && next < total {
				i := next
				next++
				out := fork_job_out(tag, i)
				os.rm(out) or {}
				pid := os.fork()
				if pid == 0 {
					os.write_file(out, work(i)) or {}
					exit(0)
				}
				pid_to_idx[pid] = i
			}
			if pid_to_idx.len == 0 {
				break
			}
			pid := os.wait()
			if idx := pid_to_idx[pid] {
				pid_to_idx.delete(pid)
				results[idx] = os.read_file(fork_job_out(tag, idx)) or { '' }
				os.rm(fork_job_out(tag, idx)) or {}
				done++
			}
		}
		return results
	}
}

fn fork_job_out(tag string, i int) string {
	return os.join_path(os.temp_dir(), 'wfork_${tag}_${os.getpid()}_${i}.txt')
}

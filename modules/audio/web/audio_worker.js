// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// audio_worker.js runs a WASI module of W that uses the `webaudio` backend of the `audio` module. `wlang -b wasm`
// builds such a module. It runs in a Web Worker, because `w_audio_write` and `w_audio_read` block with `Atomics.wait`
// until the AudioWorklet of `audio.js` frees space in or fills the ring buffer of a stream.

const RING_READ = 0; // frames read by the reader
const RING_WRITE = 1; // frames written by the writer
const RING_STOPPED = 2; // `1` while the stream is stopped, so writes and reads do not block
const RING_EVENT = 3; // pending event for `w_audio_event`, `1` for unlocked or `2` for error
const RING_HEADER_INTS = 4;

const CTRL_DONE = 0; // set to `1` by the main thread once it answered a request
const CTRL_STATUS = 1; // `0` on success
const CTRL_SAMPLE_RATE = 2;

const WASI_ESUCCESS = 0;
const WASI_EBADF = 8;
const WASI_EINVAL = 28;
const WASI_ENOSYS = 52;

// ExitStatus is the exception that `proc_exit` throws to unwind out of `_start`.
export class ExitStatus extends Error {
	constructor(code) {
		super(`exit ${code}`);
		this.code = code;
	}
}

// ringCapacity returns a power of 2 of at least `frames`, so the frame counters can wrap around.
export function ringCapacity(frames) {
	let capacity = 256;
	while (capacity < frames) {
		capacity *= 2;
	}
	return capacity;
}

// createWasiImports returns the `wasi_snapshot_preview1` fns a W module calls, without a file system.
export function createWasiImports(getMemory, options = {}) {
	const args = options.args || ['main.wasm'];
	const env = options.env || [];
	const write = options.write || ((fd, text) => (fd === 2 ? console.error : console.log)(text));
	const encoder = new TextEncoder();
	const decoder = new TextDecoder();
	const sleeper = new Int32Array(new SharedArrayBuffer(4));
	const pending = ['', '', ''];
	const view = () => new DataView(getMemory().buffer);
	const bytes = () => new Uint8Array(getMemory().buffer);
	const writeStrings = (list, ptrs, buf) => {
		const dv = view();
		const mem = bytes();
		let offset = buf;
		list.forEach((item, i) => {
			const encoded = encoder.encode(item);
			dv.setUint32(ptrs + i * 4, offset, true);
			mem.set(encoded, offset);
			mem[offset + encoded.length] = 0;
			offset += encoded.length + 1;
		});
		return WASI_ESUCCESS;
	};
	const sizes = (list, countPtr, sizePtr) => {
		const dv = view();
		dv.setUint32(countPtr, list.length, true);
		dv.setUint32(sizePtr, list.reduce((n, item) => n + encoder.encode(item).length + 1, 0), true);
		return WASI_ESUCCESS;
	};
	const nowNs = () => BigInt(Math.round((performance.timeOrigin + performance.now()) * 1e6));
	const fns = {
		args_sizes_get: (countPtr, sizePtr) => sizes(args, countPtr, sizePtr),
		args_get: (ptrs, buf) => writeStrings(args, ptrs, buf),
		environ_sizes_get: (countPtr, sizePtr) => sizes(env, countPtr, sizePtr),
		environ_get: (ptrs, buf) => writeStrings(env, ptrs, buf),
		clock_time_get: (id, precision, timePtr) => {
			const ns = id === 0 ? nowNs() : BigInt(Math.round(performance.now() * 1e6));
			view().setBigUint64(timePtr, ns, true);
			return WASI_ESUCCESS;
		},
		clock_res_get: (id, resPtr) => {
			view().setBigUint64(resPtr, 1000n, true);
			return WASI_ESUCCESS;
		},
		fd_write: (fd, iovs, iovsLen, nwrittenPtr) => {
			if (fd !== 1 && fd !== 2) {
				return WASI_EBADF;
			}
			const dv = view();
			let total = 0;
			let text = pending[fd];
			for (let i = 0; i < iovsLen; i++) {
				const ptr = dv.getUint32(iovs + i * 8, true);
				const len = dv.getUint32(iovs + i * 8 + 4, true);
				text += decoder.decode(bytes().slice(ptr, ptr + len));
				total += len;
			}
			const lines = text.split('\n');
			pending[fd] = lines.pop();
			for (const line of lines) {
				write(fd, line);
			}
			dv.setUint32(nwrittenPtr, total, true);
			return WASI_ESUCCESS;
		},
		poll_oneoff: (subs, events, count, neventsPtr) => {
			const dv = view();
			let timeoutNs = null;
			for (let i = 0; i < count; i++) {
				const sub = subs + i * 48;
				if (dv.getUint8(sub + 8) !== 0) {
					continue;
				}
				let ns = dv.getBigUint64(sub + 24, true);
				if (dv.getUint16(sub + 40, true) & 1) {
					ns = ns > nowNs() ? ns - nowNs() : 0n;
				}
				if (timeoutNs === null || ns < timeoutNs) {
					timeoutNs = ns;
				}
			}
			if (timeoutNs !== null && timeoutNs > 0n) {
				Atomics.wait(sleeper, 0, 0, Number(timeoutNs) / 1e6);
			}
			for (let i = 0; i < count; i++) {
				const event = events + i * 32;
				dv.setBigUint64(event, dv.getBigUint64(subs + i * 48, true), true);
				dv.setUint16(event + 8, 0, true);
				dv.setUint8(event + 10, dv.getUint8(subs + i * 48 + 8));
			}
			dv.setUint32(neventsPtr, count, true);
			return WASI_ESUCCESS;
		},
		random_get: (buf, len) => {
			crypto.getRandomValues(bytes().subarray(buf, buf + len));
			return WASI_ESUCCESS;
		},
		sched_yield: () => WASI_ESUCCESS,
		proc_exit: (code) => {
			for (const fd of [1, 2]) {
				if (pending[fd] !== '') {
					write(fd, pending[fd]);
					pending[fd] = '';
				}
			}
			throw new ExitStatus(code);
		},
		fd_close: () => WASI_EBADF,
		fd_fdstat_get: () => WASI_EBADF,
		fd_seek: () => WASI_EBADF,
		fd_read: () => WASI_EBADF,
		fd_prestat_get: () => WASI_EBADF,
		fd_prestat_dir_name: () => WASI_EINVAL,
	};
	// all other WASI fns are not available
	return new Proxy(fns, {
		get: (target, name) => (name in target ? target[name] : () => WASI_ENOSYS),
		has: () => true,
	});
}

// createAudioImports returns the `w_audio_*` fns of the `webaudio` backend. `host` makes the Web Audio nodes. `host.request(message)` sends a request and blocks
export function createAudioImports(getMemory, host) {
	const streams = new Map();
	let nextId = 1;
	const copyFrames = (stream, ptr, frames, isWrite) => {
		const samples = new Float32Array(getMemory().buffer, ptr, frames * stream.channels);
		const capacity = stream.capacity;
		const position = Atomics.load(stream.header, isWrite ? RING_WRITE : RING_READ);
		const start = (position & (capacity - 1)) * stream.channels;
		const first = Math.min(frames, capacity - (position & (capacity - 1))) * stream.channels;
		if (isWrite) {
			stream.data.set(samples.subarray(0, first), start);
			stream.data.set(samples.subarray(first), 0);
			Atomics.store(stream.header, RING_WRITE, (position + frames) | 0);
		} else {
			samples.set(stream.data.subarray(start, start + first), 0);
			samples.set(stream.data.subarray(0, samples.length - first), first);
			Atomics.store(stream.header, RING_READ, (position + frames) | 0);
		}
	};
	return {
		w_audio_open: (isCapture, channels, sampleRate, periodFrames, periods, infoPtr) => {
			const id = nextId++;
			const periodCount = periods > 1 ? periods : 3;
			const capacity = ringCapacity(periodFrames * periodCount);
			const header = new Int32Array(new SharedArrayBuffer(RING_HEADER_INTS * 4));
			header[RING_STOPPED] = 1;
			const data = new Float32Array(new SharedArrayBuffer(capacity * channels * 4));
			const reply = host.request({type: 'open', id, isCapture: isCapture !== 0, channels, sampleRate,
				capacity, header, data});
			if (reply[CTRL_STATUS] !== 0) {
				return 0;
			}
			streams.set(id, {header, data, channels, capacity});
			const info = new Int32Array(getMemory().buffer, infoPtr, 4);
			info[0] = channels;
			info[1] = reply[CTRL_SAMPLE_RATE];
			info[2] = periodFrames;
			info[3] = periodCount;
			return id;
		},
		w_audio_start: (id) => {
			const stream = streams.get(id);
			if (!stream) {
				return -1;
			}
			Atomics.store(stream.header, RING_STOPPED, 0);
			host.post({type: 'start', id});
			return 0;
		},
		w_audio_stop: (id) => {
			const stream = streams.get(id);
			if (!stream) {
				return -1;
			}
			Atomics.store(stream.header, RING_STOPPED, 1);
			host.post({type: 'stop', id});
			return 0;
		},
		w_audio_close: (id) => {
			streams.delete(id);
			host.post({type: 'close', id});
		},
		w_audio_write: (id, ptr, frames) => {
			const stream = streams.get(id);
			if (!stream || frames > stream.capacity) {
				return -1;
			}
			for (;;) {
				if (Atomics.load(stream.header, RING_STOPPED) === 1) {
					return frames;
				}
				const read = Atomics.load(stream.header, RING_READ);
				const used = (Atomics.load(stream.header, RING_WRITE) - read) | 0;
				if (stream.capacity - used >= frames) {
					break;
				}
				Atomics.wait(stream.header, RING_READ, read, 100);
			}
			copyFrames(stream, ptr, frames, true);
			return frames;
		},
		w_audio_read: (id, ptr, frames) => {
			const stream = streams.get(id);
			if (!stream || frames > stream.capacity) {
				return -1;
			}
			for (;;) {
				if (Atomics.load(stream.header, RING_STOPPED) === 1) {
					new Float32Array(getMemory().buffer, ptr, frames * stream.channels).fill(0);
					return frames;
				}
				const written = Atomics.load(stream.header, RING_WRITE);
				if (((written - Atomics.load(stream.header, RING_READ)) | 0) >= frames) {
					break;
				}
				Atomics.wait(stream.header, RING_WRITE, written, 100);
			}
			copyFrames(stream, ptr, frames, false);
			return frames;
		},
		w_audio_event: (id) => {
			const stream = streams.get(id);
			return stream ? Atomics.exchange(stream.header, RING_EVENT, 0) : 0;
		},
	};
}

// runModule instantiates the WASI module `wasmBytes` and runs its `_start`.
export async function runModule(wasmBytes, options, host) {
	let memory = null;
	const getMemory = () => memory;
	const imports = createWasiImports(getMemory, options);
	const audio = createAudioImports(getMemory, host);
	const wasi = new Proxy({}, {
		get: (target, name) => (name in audio ? audio[name] : imports[name]),
		has: () => true,
	});
	const {instance} = await WebAssembly.instantiate(wasmBytes, {wasi_snapshot_preview1: wasi});
	memory = instance.exports.memory;
	try {
		instance.exports._start();
	} catch (e) {
		if (e instanceof ExitStatus) {
			return e.code;
		}
		throw e;
	}
	return 0;
}

// worker side of `audio.js`. The main thread answers requests in the `Int32Array` `ctrl`.
if (typeof WorkerGlobalScope !== 'undefined' && self instanceof WorkerGlobalScope) {
	self.onmessage = async (e) => {
		const message = e.data;
		if (message.type !== 'run') {
			return;
		}
		const ctrl = message.ctrl;
		const host = {
			request: (request) => {
				Atomics.store(ctrl, CTRL_DONE, 0);
				self.postMessage(request);
				while (Atomics.wait(ctrl, CTRL_DONE, 0, 1000) === 'timed-out') {
					// the main thread is busy, keep waiting
				}
				return ctrl;
			},
			post: (request) => self.postMessage(request),
		};
		const write = (fd, text) => self.postMessage({type: 'output', fd, text});
		try {
			const bytes = await (await fetch(message.url)).arrayBuffer();
			const code = await runModule(bytes, {args: message.args, env: message.env, write}, host);
			self.postMessage({type: 'exit', code});
		} catch (err) {
			self.postMessage({type: 'output', fd: 2, text: String(err && err.stack ? err.stack : err)});
			self.postMessage({type: 'exit', code: 1});
		}
	};
}

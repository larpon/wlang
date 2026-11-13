// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// audio.js runs a WASI module of W that uses the `webaudio` backend of the `audio` module. See `README.md`.
// The module runs in the Web Worker of `audio_worker.js`. Each stream is an `AudioWorkletNode` that plays from or
// captures into a ring buffer in a `SharedArrayBuffer`. The page must be cross-origin isolated.

const RING_READ = 0;
const RING_WRITE = 1;
const RING_STOPPED = 2;
const RING_EVENT = 3;

const CTRL_DONE = 0;
const CTRL_STATUS = 1;
const CTRL_SAMPLE_RATE = 2;

const EVENT_UNLOCKED = 1;
const EVENT_ERROR = 2;

// AudioWorklet processor. Each stream has one. A quantum is 128 frames.
const processorSource = `
class WAudioProcessor extends AudioWorkletProcessor {
	constructor(options) {
		super();
		const o = options.processorOptions;
		this.header = o.header;
		this.data = o.data;
		this.channels = o.channels;
		this.capacity = o.capacity;
		this.isCapture = o.isCapture;
		this.isClosed = false;
		this.port.onmessage = (e) => { if (e.data === 'close') this.isClosed = true; };
	}
	process(inputs, outputs) {
		const mask = this.capacity - 1;
		const channels = this.channels;
		if (this.isCapture) {
			const input = inputs[0];
			if (input && input.length > 0 && Atomics.load(this.header, ${RING_STOPPED}) === 0) {
				const n = input[0].length;
				const written = Atomics.load(this.header, ${RING_WRITE});
				const used = (written - Atomics.load(this.header, ${RING_READ})) | 0;
				// a full ring drops the quantum, the module reads too slowly
				if (this.capacity - used >= n) {
					for (let i = 0; i < n; i++) {
						const base = ((written + i) & mask) * channels;
						for (let ch = 0; ch < channels; ch++) {
							const src = input[ch < input.length ? ch : input.length - 1];
							this.data[base + ch] = src[i];
						}
					}
					Atomics.store(this.header, ${RING_WRITE}, (written + n) | 0);
					Atomics.notify(this.header, ${RING_WRITE});
				}
			}
			for (const output of outputs[0]) {
				output.fill(0);
			}
			return !this.isClosed;
		}
		const output = outputs[0];
		const n = output[0].length;
		const read = Atomics.load(this.header, ${RING_READ});
		const available = (Atomics.load(this.header, ${RING_WRITE}) - read) | 0;
		const frames = Math.min(n, available);
		for (let ch = 0; ch < output.length; ch++) {
			const dst = output[ch];
			const src = ch < channels ? ch : channels - 1;
			for (let i = 0; i < frames; i++) {
				dst[i] = this.data[((read + i) & mask) * channels + src];
			}
			dst.fill(0, frames);
		}
		Atomics.store(this.header, ${RING_READ}, (read + frames) | 0);
		Atomics.notify(this.header, ${RING_READ});
		return !this.isClosed;
	}
}
registerProcessor('w-audio', WAudioProcessor);
`;

export class WAudioHost {
	constructor(options = {}) {
		this.workerUrl = options.workerUrl || new URL('./audio_worker.js', import.meta.url);
		this.onOutput = options.onOutput || ((fd, text) => (fd === 2 ? console.error : console.log)(text));
		this.streams = new Map();
		this.ctrl = new Int32Array(new SharedArrayBuffer(16));
		this.processorUrl = URL.createObjectURL(new Blob([processorSource], {type: 'application/javascript'}));
		this.unlock = this.unlock.bind(this);
		for (const name of ['touchend', 'click', 'keydown', 'pointerup']) {
			document.addEventListener(name, this.unlock, true);
		}
	}

	run(url, args = ['main.wasm'], env = []) {
		if (typeof SharedArrayBuffer === 'undefined' || !self.crossOriginIsolated) {
			return Promise.reject(new Error('audio.js needs a cross-origin isolated page (COOP and COEP headers)'));
		}
		return new Promise((resolve) => {
			const worker = new Worker(this.workerUrl, {type: 'module'});
			worker.onmessage = (e) => {
				const message = e.data;
				switch (message.type) {
				case 'open':
					this.open(message);
					break;
				case 'start':
					this.start(message.id);
					break;
				case 'stop':
					this.stop(message.id);
					break;
				case 'close':
					this.close(message.id);
					break;
				case 'output':
					this.onOutput(message.fd, message.text);
					break;
				case 'exit':
					for (const id of [...this.streams.keys()]) {
						this.close(id);
					}
					worker.terminate();
					resolve(message.code);
					break;
				}
			};
			worker.postMessage({type: 'run', url: new URL(url, location.href).href, args, env, ctrl: this.ctrl});
		});
	}

	answer(status, sampleRate) {
		this.ctrl[CTRL_STATUS] = status;
		this.ctrl[CTRL_SAMPLE_RATE] = sampleRate;
		Atomics.store(this.ctrl, CTRL_DONE, 1);
		Atomics.notify(this.ctrl, CTRL_DONE);
	}

	async open(message) {
		let ctx = null;
		try {
			const options = {latencyHint: 'interactive'};
			if (message.sampleRate > 0) {
				options.sampleRate = message.sampleRate;
			}
			try {
				ctx = new AudioContext(options);
			} catch (e) {
				ctx = new AudioContext({latencyHint: 'interactive'});
			}
			await ctx.audioWorklet.addModule(this.processorUrl);
			await ctx.suspend();
			const node = new AudioWorkletNode(ctx, 'w-audio', {
				numberOfInputs: message.isCapture ? 1 : 0,
				numberOfOutputs: 1,
				outputChannelCount: [message.channels],
				processorOptions: {header: message.header, data: message.data, channels: message.channels,
					capacity: message.capacity, isCapture: message.isCapture},
			});
			node.connect(ctx.destination);
			const stream = {ctx, node, header: message.header, isStarted: false, isUnlocked: false, media: null,
				source: null};
			this.streams.set(message.id, stream);
			if (message.isCapture) {
				const media = await navigator.mediaDevices.getUserMedia({audio: {channelCount: message.channels}});
				stream.media = media;
				stream.source = ctx.createMediaStreamSource(media);
				stream.source.connect(node);
			}
			this.answer(0, ctx.sampleRate);
		} catch (err) {
			this.onOutput(2, `audio.js: opening a stream failed: ${err}`);
			if (ctx) {
				ctx.close();
			}
			this.streams.delete(message.id);
			this.answer(1, 0);
		}
	}

	start(id) {
		const stream = this.streams.get(id);
		if (!stream) {
			return;
		}
		stream.isStarted = true;
		this.resume(stream);
	}

	// resume resumes the context of `stream`.
	// NOTE: Browsers only allow this after user interaction... *sigh*
	resume(stream) {
		stream.ctx.resume().then(() => {
			if (stream.isStarted && !stream.isUnlocked && stream.ctx.state === 'running') {
				stream.isUnlocked = true;
				Atomics.store(stream.header, RING_EVENT, EVENT_UNLOCKED);
			}
		}).catch(() => Atomics.store(stream.header, RING_EVENT, EVENT_ERROR));
	}

	unlock() {
		for (const stream of this.streams.values()) {
			if (stream.isStarted && stream.ctx.state !== 'running') {
				this.resume(stream);
			}
		}
	}

	stop(id) {
		const stream = this.streams.get(id);
		if (!stream) {
			return;
		}
		stream.isStarted = false;
		stream.ctx.suspend();
	}

	close(id) {
		const stream = this.streams.get(id);
		if (!stream) {
			return;
		}
		this.streams.delete(id);
		stream.node.port.postMessage('close');
		stream.node.disconnect();
		if (stream.source) {
			stream.source.disconnect();
		}
		if (stream.media) {
			stream.media.getTracks().forEach((track) => track.stop());
		}
		stream.ctx.close();
	}
}

export function runAudioModule(url, args, options) {
	return new WAudioHost(options).run(url, args);
}

# Web Audio for WASI modules of W

`audio.js` and `audio_worker.js` run a WebAssembly module of W (`wlang -b wasm`) that plays or captures sound with
the `webaudio` backend of the `audio` module.

The `wasm` backend has no threads and exports only `memory` and `_start`, so JavaScript can not call into the
module. The module runs its devices itself:

- the module runs in a Web Worker (`audio_worker.js`) that adds `w_audio_*` fns to the `wasi_snapshot_preview1`
  imports.
- each stream is an `AudioWorkletNode` of `audio.js` on the page. It plays from, or captures into, a ring buffer in a
  `SharedArrayBuffer`.
- `Device.pump(duration)` renders periods with the data callback and writes them to the ring buffer.
  `w_audio_write` blocks the worker with `Atomics.wait` while the ring buffer is full, so the pace of the module
  follows the sound card.

```w
$import audio
$import time

fn render(device &audio.Device, output &void, input &void, pcm_frames int) {}

fn main() {
	d := audio.new_device(data_callback: render) or { panic(err.msg()) }
	d.start() or { panic(err.msg()) }
	$if @os.wasi {
		d.pump(10 * time.second) // returns `false` if the device stopped
	} $else {
		time.sleep(10 * time.second)
	}
	d.free()
}
```

```bash
wlang -b wasm -o app.wasm app.w
```

```html
<script type="module">
	import {runAudioModule} from './audio.js';
	runAudioModule('app.wasm', ['app.wasm']).then((code) => console.log('exit', code));
</script>
```

## Requirements

- `SharedArrayBuffer` and `Atomics.wait` in workers need a cross-origin isolated page. Serve the page with the
  headers `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp`.
- Browsers start an `AudioContext` suspended. A stream plays after the first click, touch or key press on the page.
  The device then gets the `unlocked` notification. Until then, `pump` blocks once the ring buffer is full.
- Capture asks for the microphone with `getUserMedia`. `new_device` blocks until the user answers.

## Files

- `audio.js` contains the AudioWorklet processor, and `WAudioHost` and `runAudioModule` for the page.
- `audio_worker.js` is the worker. It contains the `w_audio_*` imports and a WASI subset without a file system. The
  WASI subset has arguments, environment, `stdout`/`stderr`, clocks, sleeps and random numbers. `runModule` runs a
  module with any `host`, for example a `node` test with a `worker_threads` worker.

## Imports

All values are `i32`. Frames are interleaved `f32` samples.

| Import                                                                | Returns                                 |
|-----------------------------------------------------------------------|-----------------------------------------|
| `w_audio_open(is_capture, channels, sample_rate, period_frames, periods, info)` | id `> 0`, or `0` on failure. `info` gets channels, sample rate, period frames and periods |
| `w_audio_start(id)`, `w_audio_stop(id)`                                | `0` on success                          |
| `w_audio_close(id)`                                                    |                                         |
| `w_audio_write(id, src, frames)`, `w_audio_read(id, dst, frames)`      | frames, or `-1` on failure              |
| `w_audio_event(id)`                                                    | `0` none, `1` unlocked, `2` error       |

# W `audio` module

`audio` is the official W audio library.

`audio` is heavily inspired by the excellent C single header library [`miniaudio`](https://miniaud.io/).

`audio` implements playback and capture on all major OS audio APIs and also has data conversion, DSP,
a node graph and a high level `Engine` with sounds, groups, 3D sound and resource manager.

The complete module (including codecs) are written in pure W.

The module targets anything from games to DAWs.

| Feature | Files | Use |
|---|---|---|
| Codecs | `audio.wav`, `audio.flac`, `audio.mp3`, `audio.ogg` | read and write audio files |
| PCM | `convert.w`, `channels.w`, `resample.w`, `data_converter.w`, `ring_buffer.w` | formats, channel maps, sample rates |
| DSP | `filters.w`, `effects.w`, `generators.w`, `spatial.w` | filters, effects, oscillators, 3D panning |
| Sources | `data_source.w`, `audio_buffer.w`, `decoder.w`, `encoder.w` | seekable, loopable, chainable sources |
| Graph | `node_graph.w`, `nodes.w` | routing, buses, effect chains, recording |
| Devices | `device.w`, `backends.w`, `backend_*.w` | OS audio APIs |
| Engine | `engine.w`, `resource_manager.w` | sounds, groups, listeners, loading |

All processing use interleaved `f32`. For other formats use `Device` and codecs to convert to and from other sample
formats. By far the most used internal frame format is a "PCM frame"/`pcm_frame`, which is one sample of each channel.

## Devices

```w
$import audio

fn render(device &audio.Device, output &void, input &void, pcm_frames int) {
	// fill `pcm_frames` frames of `device.playback_format()` into `output`
}

fn start_device() ! {
	device := audio.new_device(data_callback: render, playback: audio.DeviceStreamConfig{format: .s16, channels: 2})!
	device.start()!
}
```

Supported `DeviceType`s are `.playback`, `.capture`, `.duplex` or `.loopback` (`.loopback` is WASAPI only).
The data callback `pcm_frames` is always in *whole* periods of PCM frames.

Supported backends are:

| OS | Backends, in default order | Notes |
|---|---|---|
| Windows | WASAPI, DirectSound, WinMM | WASAPI and DirectSound need `-b c` |
| macOS | Core Audio | needs `-b c` |
| Linux | PulseAudio, ALSA, JACK, OSS | PulseAudio also plays on PipeWire. JACK needs `-b c` |
| FreeBSD | OSS, sndio | |
| OpenBSD | sndio, audio(4) | |
| NetBSD | audio(4) | |
| Android | AAudio, OpenSL ES | AAudio needs Android 8+. Both need `-b c` |
| Browsers | Web Audio via Emscripten (`-os wasm32_emcc`), Web Audio of a WASI module (`-b wasm`, `modules/audio/web/`) | WASI need JS glue in `modules/audio/web/` |
| All | `null` (no sound, only if asked for), `custom` | `custom` via `BackendVTable` of `ContextConfig.custom` |

### Nice to know

Devices convert the format, channels and sample rate to fit the backend(s).
Use `Device.latency_pcm_frames()` for latency compensation.

`new_context(backends: [...])` can be used to select, filter and get ordered available backends.
Use `ctx.devices(.playback)` to get a list of the devices from the OS.

OS API libraries for each backend is loaded at run time. This is to enable programs to start (and diagnose) even
on systems without a library like JACK.
Use `-d audio_backend=<name>` compile flag to force a defualt backend for a build.
`new_device` will try default backends until one opens a device.
The `null` is only ever used if *explicitly* asked for: `new_context(backends: [.null])`.

Use `Device.process` for `manual_processing` mode and devices and `custom` backends.

### OS threads

`audio` can run without OS threads, traded for performance. If you want to use threads, use the C backend via `-b c`.
Using threads enables `audio` to use a dedicated audio thread for processing sound, which should lower
overall latency in the audio system. Currently the VM, `jit` and WASI does not have thread support.
So for those backends to work programmers need to use `Device.pump` or `Engine.pump` to process audio
in the main thread. `pump` can be used in *both* threaded and non-threaded programs interchangeably
to support audio, from one code base, on platforms that differs in thread support:
Call `pump` in via the main loop instead of, for example, sleeping:

```w
$import audio
$import time

fn play_song() ! {
	engine := audio.new_engine()!
	sound := engine.new_sound_from_file('song.ogg', stream: true)!
	sound.start()
	for !sound.has_ended() && engine.pump(50 * time.millisecond) {
		// the game or UI loop
	}
}
```

Supported read and write backends that run on *all* W backends are:
PulseAudio, ALSA, OSS, sndio, audio(4) and WinMM.
On the VM and `jit` they call the OS libraries through libffi.

Supported read and write backends that run on W's *C backend* only are:
WASAPI, DirectSound, Core Audio, AAudio, OpenSL ES, JACK and Emscripten.

They use C shims and/or OS threads that call into W.

Performance of the VM allows for simple sound renders and synthesis in real time.
But using the engine with decoding and resampling likely needs `jit` or C.

## Engine

`audio.Engine` is a high-level audio processing engine aimed at game and DAW-like software.

```w
$import audio

fn play_sounds() ! {
	engine := audio.new_engine()!
	engine.play_sound('click.wav', nil)! // fire and forget
	// load and tweak
	sound := engine.new_sound_from_file('song.ogg', stream: true)!
	sound.set_volume(0.8)
	sound.set_pitch(1.5)
	sound.start()
}
```

`Sound`s has volume, pan, pitch, seeking, range, loop points and looping control.
Further more sounds also has 3D position, direction, velocity, cone, attenuation and doppler.

Use `new_sound_group` to make a sound bus. Other sounds can mix into groups and the group then control
the inputs. Groups can nest!

Use `no_device: true` for doing offline, faster than real-time, bounce renders with `Engine.read`.

### Node graph

The engine is basically a `NodeGraph`. Each node have their own input and output buses.
The outputs attach to inputs of other nodes in the graph.

Built in nodes are:
`DataSourceNode`, `SplitterNode`, `FilterNode` (low pass, high pass, band pass, notch, peaking EQ,
low and high shelf, all pass), `DelayNode` (echo), `ReverbNode`, `ChorusNode` (and flanger), `PhaserNode`,
`CompressorNode` (with sidechain input), `DistortionNode` (and bitcrusher), `PitchShiftNode`, `TremoloNode`,
`GainPanNode` and `RecorderNode`.

`NodeGraph.new_node` can make a custom node from a `NodeProcessFn`.

```w
$import audio

fn add_eq(engine &audio.Engine, sound &audio.Sound) ! {
	graph := engine.get_graph()
	eq := graph.new_filter_node(filter_type: .peaking, cutoff: 2500.0, gain_db: 4.0)!
	sound.attach_to(eq.node)!
	eq.node.attach(graph.get_endpoint())!
}
```

## Codecs

| Module | Read | Write |
|---|---|---|
| `audio.wav` | PCM 8/16/24/32, float 32/64, extensible | PCM 8/16/24/32, float |
| `audio.flac` | all of FLAC, seek tables | levels 0..8, LPC, 4..24 bits |
| `audio.mp3` | MPEG 1/2/2.5 layer III, gapless | CBR layer III, gapless tag |
| `audio.ogg` | all of Vorbis I | Vorbis I, quality -0.1..1.0 |

Use `DecodingBackend` to add a custom codec.
Both decoding and encoding works with any `io.Reader` or `io.Writer`.

See the `examples/audio/` directory for examples and inspiration.
Code your own DAW from `daw.w` or listen to SLAY Radio with `slayradio.w`!

Remember to be cautious when working with low-level sound APIs and not to damage your hearing.

Enjoy sound and music with W!

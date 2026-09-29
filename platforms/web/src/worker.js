'use strict';

const compilerWorkDir = '/w';
const maxOutputBytesPerRun = 4 * 1024 * 1024;

let wasmBinary = null;
let compiledWasmModule = null;
let moduleSourcesByPath = null;
let initialization = null;

function errorMessage(error) {
	return String(error && error.message ? error.message : error);
}

async function initialize(wasmBytes, moduleSources) {
	try {
		wasmBinary = new Uint8Array(wasmBytes);
		compiledWasmModule = await WebAssembly.compile(wasmBinary);
		moduleSourcesByPath = moduleSources;
		const result = await runCompiler(['--version'], {}, '', () => {});
		postMessage({ type: 'ready', version: result.stdout.trim() });
	} catch (error) {
		postMessage({ type: 'failed', error: errorMessage(error) });
	}
}

class BatchedOutputStream {
	constructor(streamName, onText) {
		this.streamName = streamName;
		this.onText = onText;
		this.decoder = new TextDecoder();
		this.buffer = new Uint8Array(16384);
		this.bufferedLength = 0;
		this.lastFlushTime = performance.now();
		this.allText = '';
	}

	putByte(byte) {
		if (byte === null) {
			this.flush();
			return;
		}
		this.buffer[this.bufferedLength++] = byte;
		const isBufferFull = this.bufferedLength === this.buffer.length;
		const isNewlineAfterPause = byte === 10 && performance.now() - this.lastFlushTime > 30;
		if (isBufferFull || isNewlineAfterPause) this.flush();
	}

	flush(isFinal = false) {
		const text = this.decoder.decode(this.buffer.subarray(0, this.bufferedLength), { stream: !isFinal });
		this.bufferedLength = 0;
		this.lastFlushTime = performance.now();
		if (text.length > 0) {
			this.allText += text;
			this.onText(this.streamName, text);
		}
	}
}

function writeFilesIntoWorkDir(fileSystem, extraFilesByPath) {
	for (const [path, source] of Object.entries(moduleSourcesByPath)) {
		const fullPath = `${compilerWorkDir}/${path}`;
		fileSystem.mkdirTree(fullPath.slice(0, fullPath.lastIndexOf('/')));
		fileSystem.writeFile(fullPath, source);
	}
	for (const [path, source] of Object.entries(extraFilesByPath)) {
		fileSystem.writeFile(`${compilerWorkDir}/${path}`, source);
	}
	fileSystem.chdir(compilerWorkDir);
}

async function runCompiler(argv, extraFilesByPath, stdinText, onOutput) {
	let outputBytesWritten = 0;
	const countAndForwardOutput = (streamName, text) => {
		outputBytesWritten += text.length;
		onOutput(streamName, text);
	};
	const stdout = new BatchedOutputStream('stdout', countAndForwardOutput);
	const stderr = new BatchedOutputStream('stderr', countAndForwardOutput);
	const stdinBytes = new TextEncoder().encode(stdinText || '');
	let stdinPos = 0;
	const readStdinByte = () => (stdinPos < stdinBytes.length ? stdinBytes[stdinPos++] : null);
	const byteWriterWithLimit = (stream) => (byte) => {
		stream.putByte(byte);
		if (outputBytesWritten > maxOutputBytesPerRun) {
			throw new Error(`output limit of ${maxOutputBytesPerRun >> 20} MiB reached`);
		}
	};
	const result = { code: 0, error: null, stdout: '', stderr: '', instance: null };
	try {
		const instance = await createWlang({
			wasmBinary,
			instantiateWasm: (imports, onInstantiated) => {
				WebAssembly.instantiate(compiledWasmModule, imports).then((wasmInstance) => onInstantiated(wasmInstance, compiledWasmModule));
				return {};
			},
			noInitialRun: true,
			preRun: [
				(emscriptenModule) => {
					emscriptenModule.FS.init(readStdinByte, byteWriterWithLimit(stdout), byteWriterWithLimit(stderr));
					writeFilesIntoWorkDir(emscriptenModule.FS, extraFilesByPath);
				},
			],
		});
		result.instance = instance;
		result.code = instance.callMain(argv);
	} catch (error) {
		if (error && error.name === 'ExitStatus') {
			result.code = error.status;
		} else {
			result.code = -1;
			result.error = error instanceof WebAssembly.RuntimeError ? `wasm trap: ${error.message}` : errorMessage(error);
		}
	}
	stdout.flush(true);
	stderr.flush(true);
	result.stdout = stdout.allText;
	result.stderr = stderr.allText;
	return result;
}

async function handleRunRequest(request) {
	const startTime = performance.now();
	const argv = [...request.flags, 'run', 'main.w', ...request.args];
	const postOutput = (stream, text) => postMessage({ type: 'out', id: request.id, stream, text });
	const result = await runCompiler(argv, { 'main.w': request.source }, request.stdin, postOutput);
	postMessage({ type: 'done', id: request.id, code: result.code, error: result.error, ms: performance.now() - startTime });
}

async function handleFormatRequest(request) {
	const result = await runCompiler(['fmt', '-w', 'main.w'], { 'main.w': request.source }, '', () => {});
	let source = null;
	if (result.code === 0 && result.instance) {
		source = result.instance.FS.readFile(`${compilerWorkDir}/main.w`, { encoding: 'utf8' });
	}
	const error = source === null ? (result.error || result.stderr || result.stdout || 'fmt failed') : null;
	postMessage({ type: 'formatted', id: request.id, source, error });
}

onmessage = async (event) => {
	const request = event.data;
	if (request.type === 'init') {
		initialization = initialize(request.wasm, request.stdlib);
		return;
	}
	await initialization;
	if (request.type === 'run') await handleRunRequest(request);
	else if (request.type === 'fmt') await handleFormatRequest(request);
};

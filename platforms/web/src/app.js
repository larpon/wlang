'use strict';

const draftStorageKey = 'w-playground-draft';
const themeStorageKey = 'w-playground-theme';
const splitStorageKey = 'w-playground-split';
const mainFileDiagnosticPattern = /^main\.w:(\d+):(\d+): (error|warning|notice)/;
const sharedInputFieldNames = ['flags', 'args', 'stdin'];

const safeLocalStorage = {
	get(key) {
		try {
			return localStorage.getItem(key);
		} catch {
			return null;
		}
	},
	set(key, value) {
		try {
			localStorage.setItem(key, value);
		} catch {}
	},
};

const ansiBaseColors = [
	'#1e1e1e', '#e5534b', '#57ab5a', '#c69026', '#539bf5', '#b083f0', '#39c5cf', '#d1d5da',
	'#6e7681', '#ff7b72', '#7ee787', '#f2cc60', '#79c0ff', '#d2a8ff', '#56d4dd', '#ffffff',
];

function xterm256Color(index) {
	if (index < 16) return ansiBaseColors[index];
	if (index >= 232) {
		const gray = 8 + (index - 232) * 10;
		return `rgb(${gray},${gray},${gray})`;
	}
	const cubeIndex = index - 16;
	const cubeLevel = (step) => (step === 0 ? 0 : 55 + step * 40);
	return `rgb(${cubeLevel(Math.floor(cubeIndex / 36))},${cubeLevel(Math.floor(cubeIndex / 6) % 6)},${cubeLevel(cubeIndex % 6)})`;
}

function defaultTextStyle() {
	return { fg: null, bg: null, bold: false, dim: false, italic: false, underline: false, inverse: false };
}

class AnsiOutput {
	constructor(element) {
		this.element = element;
		this.clear();
	}

	clear() {
		this.element.textContent = '';
		this.style = defaultTextStyle();
		this.incompleteEscape = '';
	}

	applySgrCodes(codes) {
		const style = this.style;
		if (codes.length === 0) codes = [0];
		for (let i = 0; i < codes.length; i++) {
			const code = codes[i];
			const colorTarget = code === 38 ? 'fg' : 'bg';
			if (code === 0) Object.assign(style, defaultTextStyle());
			else if (code === 1) style.bold = true;
			else if (code === 2) style.dim = true;
			else if (code === 3) style.italic = true;
			else if (code === 4) style.underline = true;
			else if (code === 7) style.inverse = true;
			else if (code === 22) style.bold = style.dim = false;
			else if (code === 23) style.italic = false;
			else if (code === 24) style.underline = false;
			else if (code === 27) style.inverse = false;
			else if (code >= 30 && code <= 37) style.fg = ansiBaseColors[code - 30];
			else if (code >= 90 && code <= 97) style.fg = ansiBaseColors[code - 90 + 8];
			else if (code >= 40 && code <= 47) style.bg = ansiBaseColors[code - 40];
			else if (code >= 100 && code <= 107) style.bg = ansiBaseColors[code - 100 + 8];
			else if (code === 39) style.fg = null;
			else if (code === 49) style.bg = null;
			else if ((code === 38 || code === 48) && codes[i + 1] === 5) {
				style[colorTarget] = xterm256Color(codes[i + 2] || 0);
				i += 2;
			} else if ((code === 38 || code === 48) && codes[i + 1] === 2) {
				style[colorTarget] = `rgb(${codes[i + 2] || 0},${codes[i + 3] || 0},${codes[i + 4] || 0})`;
				i += 4;
			}
		}
	}

	appendStyledText(text, extraClass) {
		if (!text) return;
		const style = this.style;
		const isStyled = style.fg || style.bg || style.bold || style.dim || style.italic || style.underline || style.inverse;
		if (!isStyled && !extraClass) {
			this.element.append(text);
			return;
		}
		const span = document.createElement('span');
		if (extraClass) span.className = extraClass;
		let { fg, bg } = style;
		if (style.inverse) [fg, bg] = [bg || 'var(--out-bg)', fg || 'var(--out-fg)'];
		if (fg) span.style.color = fg;
		if (bg) span.style.backgroundColor = bg;
		if (style.bold) span.style.fontWeight = '700';
		if (style.dim) span.style.opacity = '0.6';
		if (style.italic) span.style.fontStyle = 'italic';
		if (style.underline) span.style.textDecoration = 'underline';
		span.textContent = text;
		this.element.append(span);
	}

	write(text, streamName) {
		const extraClass = streamName === 'stderr' ? 'stderr' : '';
		const input = this.incompleteEscape + text;
		this.incompleteEscape = '';
		let plainRun = '';
		let pos = 0;
		while (pos < input.length) {
			const char = input[pos];
			if (char === '\x1b') {
				this.appendStyledText(plainRun, extraClass);
				plainRun = '';
				const escape = /^\x1b\[([0-9;?]*)([A-Za-z])/.exec(input.slice(pos));
				if (!escape) {
					const mayBeSplitAcrossWrites = input.length - pos < 32;
					if (mayBeSplitAcrossWrites) {
						this.incompleteEscape = input.slice(pos);
						return;
					}
					pos++;
					continue;
				}
				const [sequence, params, command] = escape;
				if (command === 'm') this.applySgrCodes(params.split(';').filter((param) => param !== '').map(Number));
				else if (command === 'J' && (params === '2' || params === '3')) this.element.textContent = '';
				pos += sequence.length;
			} else {
				const isLoneCarriageReturn = char === '\r' && input[pos + 1] !== '\n';
				if (!isLoneCarriageReturn) plainRun += char;
				pos++;
			}
		}
		this.appendStyledText(plainRun, extraClass);
	}

	appendNote(text, noteClass = 'note') {
		const span = document.createElement('span');
		span.className = noteClass;
		span.textContent = text;
		this.element.append(span);
	}
}

async function compressToUrlSafeBase64(text) {
	const compressed = new Blob([text]).stream().pipeThrough(new CompressionStream('deflate-raw'));
	const bytes = new Uint8Array(await new Response(compressed).arrayBuffer());
	let binary = '';
	for (const byte of bytes) binary += String.fromCharCode(byte);
	return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function decompressFromUrlSafeBase64(encoded) {
	const binary = atob(encoded.replace(/-/g, '+').replace(/_/g, '/'));
	const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
	const decompressed = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
	return new Response(decompressed).text();
}

class CompilerWorker {
	constructor({ onReady, onFailed }) {
		this.onReady = onReady;
		this.onFailed = onFailed;
		this.nextRequestId = 1;
		this.pendingRequests = new Map();
		this.start();
	}

	start() {
		this.isReady = false;
		const assets = self.W_ASSETS;
		if (!assets) {
			this.onFailed('assets.js is missing, build the playground with platforms/web/build.sh');
			return;
		}
		if (!this.workerUrl) {
			const workerSource = `${assets.wlang_js}\n${assets.worker_js}`;
			this.workerUrl = URL.createObjectURL(new Blob([workerSource], { type: 'text/javascript' }));
			this.wasmBytes = Uint8Array.from(atob(assets.wasm), (char) => char.charCodeAt(0));
		}
		try {
			this.worker = new Worker(this.workerUrl);
		} catch (error) {
			this.onFailed(`the browser refused to start the compiler worker: ${error.message}`);
			return;
		}
		this.worker.onmessage = (event) => this.handleMessage(event.data);
		this.worker.onerror = (event) => this.onFailed(event.message || 'the compiler worker failed to start');
		this.worker.postMessage({ type: 'init', wasm: this.wasmBytes, stdlib: assets.stdlib });
	}

	restart() {
		if (this.worker) this.worker.terminate();
		for (const pending of this.pendingRequests.values()) pending.resolve(null);
		this.pendingRequests.clear();
		this.start();
	}

	handleMessage(message) {
		if (message.type === 'ready') {
			this.isReady = true;
			this.onReady(message.version);
			return;
		}
		if (message.type === 'failed') {
			this.onFailed(message.error);
			return;
		}
		const pending = this.pendingRequests.get(message.id);
		if (!pending) return;
		if (message.type === 'out') {
			pending.onOutput(message.stream, message.text);
		} else {
			this.pendingRequests.delete(message.id);
			pending.resolve(message);
		}
	}

	request(request, onOutput = () => {}) {
		const id = this.nextRequestId++;
		return new Promise((resolve) => {
			this.pendingRequests.set(id, { resolve, onOutput });
			this.worker.postMessage({ ...request, id });
		});
	}
}

const byId = (id) => document.getElementById(id);
const ui = {
	runButton: byId('run'),
	runButtonLabel: document.querySelector('#run .label'),
	formatButton: byId('format'),
	shareButton: byId('share'),
	exampleSelect: byId('examples'),
	compilerStatus: byId('status'),
	compilerStatusText: document.querySelector('#status .text'),
	version: byId('version'),
	output: byId('output'),
	outputStatus: byId('out-status'),
	clearButton: byId('clear'),
	flags: byId('flags'),
	args: byId('args'),
	stdin: byId('stdin'),
	themeButton: byId('theme'),
	toast: byId('toast'),
	tabs: document.querySelectorAll('.tab'),
	splitHandle: byId('split'),
	main: document.querySelector('main'),
};

const output = new AnsiOutput(ui.output);
let examples = [];
let isProgramRunning = false;
let draftSaveTimer = 0;
let toastHideTimer = 0;

function removeShareHashFromUrl() {
	if (location.hash) history.replaceState(null, '', location.pathname + location.search);
}

const editor = new CodeEditor(byId('editor'), {
	onRun: () => runOrStop(),
	onFormat: () => formatSource(),
	onChange: (source) => {
		clearTimeout(draftSaveTimer);
		draftSaveTimer = setTimeout(() => safeLocalStorage.set(draftStorageKey, source), 300);
		removeShareHashFromUrl();
	},
});

const compiler = new CompilerWorker({
	onReady(version) {
		setCompilerStatus('ready', 'Ready');
		ui.version.textContent = version;
		ui.runButton.disabled = false;
		ui.formatButton.disabled = false;
	},
	onFailed(error) {
		setCompilerStatus('error', 'Compiler failed to load');
		output.clear();
		output.appendNote(`The W compiler could not be loaded: ${error}\n`, 'stderr');
	},
});

function setCompilerStatus(kind, text) {
	ui.compilerStatus.dataset.kind = kind;
	ui.compilerStatusText.textContent = text;
}

function setOutputStatus(kind, text) {
	ui.outputStatus.dataset.kind = kind;
	ui.outputStatus.textContent = text;
}

function showToast(text) {
	ui.toast.textContent = text;
	ui.toast.classList.add('show');
	clearTimeout(toastHideTimer);
	toastHideTimer = setTimeout(() => ui.toast.classList.remove('show'), 2200);
}

function splitWords(text) {
	return text.trim() === '' ? [] : text.trim().split(/\s+/);
}

function selectTab(tabName) {
	for (const tab of ui.tabs) {
		const isSelected = tab.dataset.tab === tabName;
		tab.setAttribute('aria-selected', isSelected);
		byId(`panel-${tab.dataset.tab}`).hidden = !isSelected;
	}
}

function makeDiagnosticLink(lineText, diagnostic) {
	const [, line, column, severity] = diagnostic;
	const link = document.createElement('a');
	link.className = `diag ${severity}`;
	link.href = '#';
	link.textContent = lineText;
	link.addEventListener('click', (event) => {
		event.preventDefault();
		editor.moveCursorTo(Number(line), Number(column));
	});
	return link;
}

function linkDiagnosticsToEditor() {
	const errorLines = [];
	const textNodes = [];
	const walker = document.createTreeWalker(ui.output, NodeFilter.SHOW_TEXT);
	for (let node; (node = walker.nextNode());) textNodes.push(node);
	for (const textNode of textNodes) {
		const lines = textNode.textContent.split(/(?<=\n)/);
		if (!lines.some((line) => mainFileDiagnosticPattern.test(line))) continue;
		const replacement = document.createDocumentFragment();
		for (const line of lines) {
			const diagnostic = mainFileDiagnosticPattern.exec(line);
			if (diagnostic) {
				errorLines.push(Number(diagnostic[1]));
				replacement.append(makeDiagnosticLink(line, diagnostic));
			} else {
				replacement.append(line);
			}
		}
		textNode.replaceWith(replacement);
	}
	editor.markErrorLines(errorLines);
}

function setProgramRunning(isRunning) {
	isProgramRunning = isRunning;
	ui.runButton.classList.toggle('stop', isRunning);
	ui.runButtonLabel.textContent = isRunning ? 'Stop' : 'Run';
	ui.runButton.title = isRunning ? 'Stop the program' : 'Run (Ctrl+Enter)';
	ui.formatButton.disabled = isRunning;
}

function stopProgram() {
	compiler.restart();
	setProgramRunning(false);
	output.appendNote('\n■ stopped\n');
	setOutputStatus('error', 'Stopped');
	setCompilerStatus('loading', 'Restarting compiler…');
}

function formatDuration(ms) {
	return ms < 1000 ? `${Math.round(ms)} ms` : `${(ms / 1000).toFixed(2)} s`;
}

async function runOrStop() {
	if (isProgramRunning) {
		stopProgram();
		return;
	}
	if (!compiler.isReady) return;
	selectTab('output');
	setProgramRunning(true);
	output.clear();
	editor.markErrorLines([]);
	const flags = splitWords(ui.flags.value);
	const args = splitWords(ui.args.value);
	output.appendNote(`$ wlang ${[...flags, 'run', 'main.w', ...args].join(' ')}\n`, 'prompt');
	setOutputStatus('busy', 'Running…');
	const result = await compiler.request(
		{ type: 'run', source: editor.value, flags, args, stdin: ui.stdin.value },
		(streamName, text) => {
			const isScrolledToBottom = ui.output.scrollHeight - ui.output.scrollTop - ui.output.clientHeight < 40;
			output.write(text, streamName);
			if (isScrolledToBottom) ui.output.scrollTop = ui.output.scrollHeight;
		},
	);
	const wasStopped = result === null;
	if (wasStopped) return;
	setProgramRunning(false);
	if (result.error) output.appendNote(`\n${result.error}\n`, 'stderr');
	linkDiagnosticsToEditor();
	const duration = formatDuration(result.ms);
	if (result.code === 0) setOutputStatus('ok', `Exited normally · ${duration}`);
	else setOutputStatus('error', `Exit code ${result.code} · ${duration}`);
	ui.output.scrollTop = ui.output.scrollHeight;
}

function replaceEditorSourceUndoably(source) {
	const textarea = editor.input;
	textarea.focus();
	textarea.setSelectionRange(0, textarea.value.length);
	editor.replaceSelectionUndoably(source);
	textarea.setSelectionRange(0, 0);
	textarea.scrollTop = 0;
}

async function formatSource() {
	if (!compiler.isReady || isProgramRunning) return;
	const result = await compiler.request({ type: 'fmt', source: editor.value });
	if (!result) return;
	if (result.source === null) {
		selectTab('output');
		output.clear();
		output.appendNote('$ wlang fmt main.w\n', 'prompt');
		output.write(result.error, 'stderr');
		linkDiagnosticsToEditor();
		setOutputStatus('error', 'Format failed');
		return;
	}
	if (result.source !== editor.value) replaceEditorSourceUndoably(result.source);
	showToast('Formatted');
}

async function copyShareLink() {
	const params = new URLSearchParams({ code: await compressToUrlSafeBase64(editor.value) });
	for (const fieldName of sharedInputFieldNames) {
		if (ui[fieldName].value.trim() !== '') params.set(fieldName, ui[fieldName].value);
	}
	const url = `${location.origin}${location.pathname}#${params}`;
	history.replaceState(null, '', url);
	try {
		await navigator.clipboard.writeText(url);
		showToast('Link copied to the clipboard');
	} catch {
		showToast('Link is in the address bar');
	}
}

function showExampleInEditor(example) {
	editor.value = example.source;
	ui.args.value = example.args || '';
	ui.exampleSelect.value = example.id;
}

function loadExampleById(id) {
	const example = examples.find((candidate) => candidate.id === id);
	if (!example) return;
	showExampleInEditor(example);
	safeLocalStorage.set(draftStorageKey, example.source);
	removeShareHashFromUrl();
	editor.focus();
}

const wheelPixelsPerExample = 50;
const wheelPixelsPerLine = 33;
let exampleWheelPixels = 0;

function stepExampleWithWheel(event) {
	event.preventDefault();
	const isLineMode = event.deltaMode === WheelEvent.DOM_DELTA_LINE;
	exampleWheelPixels += isLineMode ? event.deltaY * wheelPixelsPerLine : event.deltaY;
	if (Math.abs(exampleWheelPixels) < wheelPixelsPerExample) return;
	const step = Math.sign(exampleWheelPixels);
	exampleWheelPixels = 0;
	const currentIndex = examples.findIndex((example) => example.id === ui.exampleSelect.value);
	const nextIndex = Math.min(examples.length - 1, Math.max(0, currentIndex + step));
	if (nextIndex !== currentIndex) loadExampleById(examples[nextIndex].id);
}

function applyTheme(theme) {
	const isExplicit = theme === 'light' || theme === 'dark';
	if (isExplicit) document.documentElement.dataset.theme = theme;
	else delete document.documentElement.dataset.theme;
	ui.themeButton.dataset.mode = isExplicit ? theme : 'auto';
	ui.themeButton.title = `Theme: ${ui.themeButton.dataset.mode}`;
}

function cycleTheme() {
	const nextTheme = { auto: 'light', light: 'dark', dark: 'auto' }[ui.themeButton.dataset.mode || 'auto'];
	const storedTheme = nextTheme === 'auto' ? '' : nextTheme;
	safeLocalStorage.set(themeStorageKey, storedTheme);
	applyTheme(storedTheme);
}

function setupSplitHandle() {
	const savedPercent = Number(safeLocalStorage.get(splitStorageKey));
	if (savedPercent > 10 && savedPercent < 90) ui.main.style.setProperty('--split', `${savedPercent}%`);
	let isDragging = false;
	ui.splitHandle.addEventListener('pointerdown', (event) => {
		isDragging = true;
		ui.splitHandle.setPointerCapture(event.pointerId);
		document.body.classList.add('dragging');
	});
	ui.splitHandle.addEventListener('pointermove', (event) => {
		if (!isDragging) return;
		const bounds = ui.main.getBoundingClientRect();
		const isStackedVertically = getComputedStyle(ui.main).flexDirection === 'column';
		const percent = isStackedVertically
			? ((event.clientY - bounds.top) / bounds.height) * 100
			: ((event.clientX - bounds.left) / bounds.width) * 100;
		const clampedPercent = Math.min(85, Math.max(15, percent));
		ui.main.style.setProperty('--split', `${clampedPercent}%`);
		safeLocalStorage.set(splitStorageKey, String(clampedPercent));
	});
	const endDrag = () => {
		isDragging = false;
		document.body.classList.remove('dragging');
	};
	ui.splitHandle.addEventListener('pointerup', endDrag);
	ui.splitHandle.addEventListener('pointercancel', endDrag);
}

function fillExampleSelect() {
	let group = null;
	for (const example of examples) {
		if (!group || group.label !== example.category) {
			group = document.createElement('optgroup');
			group.label = example.category;
			ui.exampleSelect.append(group);
		}
		const option = document.createElement('option');
		option.value = example.id;
		option.textContent = example.title;
		group.append(option);
	}
}

function clearOutput() {
	output.clear();
	editor.markErrorLines([]);
	ui.outputStatus.textContent = '';
}

function bindEvents() {
	ui.runButton.addEventListener('click', () => runOrStop());
	ui.formatButton.addEventListener('click', () => formatSource());
	ui.shareButton.addEventListener('click', () => copyShareLink());
	ui.clearButton.addEventListener('click', () => clearOutput());
	ui.exampleSelect.addEventListener('change', () => loadExampleById(ui.exampleSelect.value));
	ui.exampleSelect.addEventListener('wheel', (event) => stepExampleWithWheel(event), { passive: false });
	ui.themeButton.addEventListener('click', () => cycleTheme());
	for (const tab of ui.tabs) tab.addEventListener('click', () => selectTab(tab.dataset.tab));
	document.addEventListener('keydown', (event) => {
		if ((event.ctrlKey || event.metaKey) && event.key === 'Enter' && event.target !== editor.input) {
			event.preventDefault();
			runOrStop();
		}
	});
}

async function loadInitialSource() {
	const hashParams = new URLSearchParams(location.hash.slice(1));
	if (hashParams.has('code')) {
		for (const fieldName of sharedInputFieldNames) ui[fieldName].value = hashParams.get(fieldName) || '';
		try {
			editor.value = await decompressFromUrlSafeBase64(hashParams.get('code'));
			return;
		} catch {
			showToast('The shared link is damaged');
		}
	} else if (hashParams.has('example')) {
		const example = examples.find((candidate) => candidate.id === hashParams.get('example'));
		if (example) {
			showExampleInEditor(example);
			return;
		}
	}
	const draft = safeLocalStorage.get(draftStorageKey);
	if (draft !== null) editor.value = draft;
	else if (examples.length) showExampleInEditor(examples[0]);
}

async function initializePage() {
	applyTheme(safeLocalStorage.get(themeStorageKey));
	setupSplitHandle();
	bindEvents();
	examples = self.W_ASSETS ? self.W_ASSETS.examples : [];
	fillExampleSelect();
	await loadInitialSource();
	editor.focus();
}

initializePage();

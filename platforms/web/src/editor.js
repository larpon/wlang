'use strict';

let editorWasm = null;
const editorWasmReady = typeof createEditorWasm === 'function'
	? createEditorWasm().then((module) => (editorWasm = module))
	: Promise.reject(new Error('editor_wasm.js is missing'));

function callEditorWasm(exportName, text, ...extraArgs) {
	const textPtr = editorWasm.stringToNewUTF8(text);
	try {
		return editorWasm[`_${exportName}`](textPtr, editorWasm.lengthBytesUTF8(text), ...extraArgs);
	} finally {
		editorWasm._free(textPtr);
	}
}

function callEditorWasmForText(exportName, text, ...extraArgs) {
	return editorWasm.UTF8ToString(callEditorWasm(exportName, text, ...extraArgs));
}

function escapeHtml(text) {
	return text.replace(/[&<>]/g, (char) => (char === '&' ? '&amp;' : char === '<' ? '&lt;' : '&gt;'));
}

function highlightW(source) {
	return editorWasm ? callEditorWasmForText('w_editor_highlight', source) : escapeHtml(source);
}

function currentLineBeforeCursor(textarea) {
	const textBefore = textarea.value.slice(0, textarea.selectionStart);
	return textBefore.slice(textBefore.lastIndexOf('\n') + 1);
}

class CodeEditor {
	constructor(root, { onRun, onFormat, onChange }) {
		this.gutter = root.querySelector('.gutter');
		this.highlightLayer = root.querySelector('.highlight');
		this.input = root.querySelector('textarea');
		this.onRun = onRun;
		this.onFormat = onFormat;
		this.onChange = onChange;
		this.errorLines = new Set();
		this.renderedLineCount = 0;
		this.isGutterStale = false;
		this.input.addEventListener('input', () => {
			this.render();
			this.onChange(this.value);
		});
		this.input.addEventListener('scroll', () => this.syncLayersToScroll());
		this.input.addEventListener('keydown', (event) => this.handleKeydown(event));
		this.render();
		editorWasmReady.then(() => this.render(), (error) => console.error(error));
	}

	get value() {
		return this.input.value;
	}

	set value(source) {
		this.input.value = source;
		this.input.setSelectionRange(0, 0);
		this.input.scrollTop = 0;
		this.errorLines.clear();
		this.render();
	}

	focus() {
		this.input.focus();
	}

	render() {
		const source = this.input.value;
		this.highlightLayer.innerHTML = highlightW(source) + '\n ';
		const lineCount = source.split('\n').length;
		if (lineCount !== this.renderedLineCount || this.isGutterStale) {
			let html = '';
			for (let line = 1; line <= lineCount; line++) {
				html += this.errorLines.has(line) ? `<div class="err">${line}</div>` : `<div>${line}</div>`;
			}
			this.gutter.innerHTML = html + '<div>&nbsp;</div>';
			this.renderedLineCount = lineCount;
			this.isGutterStale = false;
		}
		this.syncLayersToScroll();
	}

	syncLayersToScroll() {
		const { scrollLeft, scrollTop } = this.input;
		this.highlightLayer.style.transform = `translate(${-scrollLeft}px, ${-scrollTop}px)`;
		this.gutter.style.transform = `translateY(${-scrollTop}px)`;
	}

	markErrorLines(lineNumbers) {
		this.errorLines = new Set(lineNumbers);
		this.isGutterStale = true;
		this.render();
	}

	moveCursorTo(line, column) {
		const lines = this.input.value.split('\n');
		let offset = 0;
		for (let i = 0; i < Math.min(line - 1, lines.length); i++) offset += lines[i].length + 1;
		offset += Math.max(0, Math.min((column || 1) - 1, (lines[line - 1] || '').length));
		this.input.focus();
		this.input.setSelectionRange(offset, offset);
		const lineHeight = parseFloat(getComputedStyle(this.input).lineHeight);
		this.input.scrollTop = Math.max(0, (line - 1) * lineHeight - this.input.clientHeight / 3);
	}

	replaceSelectionUndoably(text) {
		if (!document.execCommand('insertText', false, text)) {
			this.input.setRangeText(text, this.input.selectionStart, this.input.selectionEnd, 'end');
			this.render();
			this.onChange(this.value);
		}
	}

	handleKeydown(event) {
		const hasCtrlOrCmd = event.ctrlKey || event.metaKey;
		const isKeyF = event.key === 'F' || event.key === 'f';
		if (hasCtrlOrCmd && event.key === 'Enter') {
			event.preventDefault();
			this.onRun();
		} else if ((hasCtrlOrCmd || event.altKey) && event.shiftKey && isKeyF) {
			event.preventDefault();
			this.onFormat();
		} else if (!editorWasm) {
			return;
		} else if (event.key === 'Tab' && !hasCtrlOrCmd && !event.altKey) {
			event.preventDefault();
			this.changeIndentation(event.shiftKey);
		} else if (event.key === 'Enter' && !hasCtrlOrCmd && !event.shiftKey && !event.altKey) {
			event.preventDefault();
			this.insertNewlineWithIndentation();
		} else if (event.key === '}' && !hasCtrlOrCmd) {
			this.outdentClosingBrace(event);
		}
	}

	insertNewlineWithIndentation() {
		const textarea = this.input;
		const nextChar = textarea.value.charCodeAt(textarea.selectionEnd) || 0;
		const insertion = callEditorWasmForText('w_editor_newline_insert', currentLineBeforeCursor(textarea), nextChar);
		const cursorAfter = textarea.selectionStart + insertion.indexOf('\n', 1);
		this.replaceSelectionUndoably(insertion);
		if (insertion.indexOf('\n', 1) > 0) textarea.setSelectionRange(cursorAfter, cursorAfter);
	}

	outdentClosingBrace(event) {
		const textarea = this.input;
		const isBraceOutdent = callEditorWasm('w_editor_is_brace_outdent', currentLineBeforeCursor(textarea));
		if (isBraceOutdent && textarea.selectionStart === textarea.selectionEnd) {
			event.preventDefault();
			textarea.setSelectionRange(textarea.selectionStart - 1, textarea.selectionStart);
			this.replaceSelectionUndoably('}');
		}
	}

	changeIndentation(isOutdent) {
		const textarea = this.input;
		const { selectionStart, selectionEnd, value } = textarea;
		if (!isOutdent && !value.slice(selectionStart, selectionEnd).includes('\n')) {
			this.replaceSelectionUndoably('\t');
			return;
		}
		const firstLineStart = value.lastIndexOf('\n', selectionStart - 1) + 1;
		const selectedLines = value.slice(firstLineStart, selectionEnd);
		const reindented = callEditorWasmForText('w_editor_reindent', selectedLines, isOutdent ? 1 : 0);
		textarea.setSelectionRange(firstLineStart, selectionEnd);
		this.replaceSelectionUndoably(reindented);
		textarea.setSelectionRange(firstLineStart, firstLineStart + reindented.length);
	}
}

const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { test } = require('node:test');
const { runInNewContext } = require('node:vm');
const ts = require('typescript');

// Load the actual TypeScript modules with a fresh WebView and browser adapters per test.
function loadModule(path, globals, modules = {}) {
    const file = join(__dirname, '..', 'src', path);
    const { outputText } = ts.transpileModule(readFileSync(file, 'utf8'), {
        compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
    });
    const exports = {};
    runInNewContext(outputText, {
        ...globals, exports,
        require(name) {
            assert.ok(Object.hasOwn(modules, name), 'Unexpected import: ' + name);
            return modules[name];
        },
    }, { filename: file });
    return exports;
}

function terminal() {
    const sent = [];
    const writes = [];
    const terminalInput = { postMessage: text => sent.push(text) };
    const { TerminalAddon } = loadModule('terminal/terminalAddon.ts', {
        window: { webkit: { messageHandlers: { terminalInput } } },
        setTimeout: callback => callback(),
    }, { '@xterm/addon-fit': { FitAddon: class { activate() {} } } });
    const addon = new TerminalAddon();
    const term = {
        cols: 80, rows: 25, write: text => writes.push(text),
        onData(fn) { this.type = fn; },
        onResize(fn) { this.resize = fn; },
    };
    addon.activate(term);
    return { term, addon, sent, writes };
}

test('terminal submits the edited line once after cursor movement and resize', () => {
    const { term, sent } = terminal();
    term.type('ac');
    term.type('\x1b[D');
    term.type('b');
    term.resize({ cols: 40, rows: 10 });
    assert.deepEqual(sent, []);
    term.type('\r');
    assert.deepEqual(sent, ['abc\n']);
});

test('terminal normalizes pasted CRLF/LF and waits for Enter on the last line', () => {
    const { term, sent } = terminal();
    term.type('first\r\nsecond\nthird');
    assert.deepEqual(sent, ['first\n', 'second\n']);
    term.type('\r');
    assert.deepEqual(sent, ['first\n', 'second\n', 'third\n']);
});

test('terminal redraw strips the entire title sequence for both OSC terminators', () => {
    for (const end of ['\x07', '\x1b\\']) {
        const { term, addon, writes } = terminal();
        addon.processTerminalOutput('\x1b]0;title' + end + 'prompt> ');
        term.type('a');
        assert.equal(writes.at(-1), 'prompt> a');
    }
});

test('diff Keep and Undo send the current file URL to Swift and hide the buttons', () => {
    const messages = [];
    const elements = {
        'file-path': {},
        'choice-buttons': { classList: new Set() },
        'keep-button': new EventTarget(),
        'undo-button': new EventTarget(),
    };
    const classes = elements['choice-buttons'].classList;
    classes.remove = classes.delete;
    const swiftHandler = { postMessage: ({ event, data }) => messages.push([event, data.filePath]) };
    const ui = loadModule('diffView/js/ui-controller.ts', {
        document: { getElementById: id => elements[id] },
        window: { webkit: { messageHandlers: { swiftHandler } } },
    });
    ui.setupUI('file:///first.swift', 'none');
    elements['keep-button'].dispatchEvent(new Event('click'));
    assert.ok(classes.has('hidden'));
    ui.updateFileMetadata('file:///second.swift', 'none');
    assert.equal(elements['file-path'].textContent, 'second.swift');
    assert.ok(!classes.has('hidden'));
    elements['undo-button'].dispatchEvent(new Event('click'));
    assert.ok(classes.has('hidden'));
    assert.deepEqual(messages, [
        ['keepButtonClicked', 'file:///first.swift'],
        ['undoButtonClicked', 'file:///second.swift'],
    ]);
});

test('diff counts follow Monaco updates including insertions and deletions before line one', () => {
    const elements = { container: { style: {} }, 'additions-count': {}, 'deletions-count': {} };
    let changes = null;
    const editor = {
        onDidUpdateDiff(fn) { this.update = fn; },
        setModel(model) { this.model = model; },
        getModel() { return this.model; },
        getLineChanges() { return changes; },
        layout() {},
    };
    const diff = loadModule('diffView/js/monaco-diff-editor.ts', {
        document: { getElementById: id => elements[id] },
        window: { innerHeight: 600, addEventListener() {} },
        setTimeout: fn => fn(),
    }, {
        'monaco-editor/esm/vs/editor/editor.api': { editor: {
            createDiffEditor: () => editor, createModel: () => ({}), setTheme() {},
        } },
    });
    diff.initDiffEditor('a', 'b\na');
    function check(originalStartLineNumber, originalEndLineNumber, modifiedStartLineNumber, modifiedEndLineNumber, plus, minus) {
        changes = [{ originalStartLineNumber, originalEndLineNumber, modifiedStartLineNumber, modifiedEndLineNumber }];
        editor.update();
        assert.equal(elements['additions-count'].textContent, plus);
        assert.equal(elements['deletions-count'].textContent, minus);
    }
    check(0, 0, 1, 1, '+1', '-0');
    check(1, 1, 0, 0, '+0', '-1');
    check(2, 3, 2, 4, '+3', '-2');
});

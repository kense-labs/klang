'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const Module = require('node:module');
const os = require('node:os');
const path = require('node:path');
const { settings, stdlibDirectories, argumentsFor } = require('../src/config');

function makeUri(fsPath, scheme = 'file') {
    return {
        scheme,
        fsPath,
        toString: () => `${scheme}://${fsPath}`,
    };
}

function makeDoc(fsPath, text, opts = {}) {
    const scheme = opts.scheme || 'file';
    const doc = {
        languageId: opts.languageId ?? 'klang',
        uri: makeUri(fsPath, scheme),
        isDirty: !!opts.isDirty,
        isUntitled: !!opts.isUntitled,
        getText: () => text,
        setText(t) { text = t; },
        positionAt(offset) {
            let line = 0, ch = 0;
            for (let i = 0; i < offset && i < text.length; i++) {
                if (text[i] === '\n') { line++; ch = 0; }
                else ch++;
            }
            return new Position(line, ch);
        },
        save: opts.save || (async () => {
            doc.isDirty = false;
            doc.isUntitled = false;
            return true;
        }),
    };
    return doc;
}

class Position {
    constructor(line, character) { this.line = line; this.character = character; }
    isBefore(other) { return this.line < other.line || (this.line === other.line && this.character < other.character); }
    isEqual(other) { return this.line === other.line && this.character === other.character; }
}

class Range {
    constructor(a, b, c, d) {
        if (a instanceof Position) { this.start = a; this.end = b; }
        else { this.start = new Position(a, b); this.end = new Position(c, d); }
    }
    isEqual(other) { return this.start.isEqual(other.start) && this.end.isEqual(other.end); }
}

class Location {
    constructor(uri, range) { this.uri = uri; this.range = range; }
}

class Diagnostic {
    constructor(range, message, severity) { this.range = range; this.message = message; this.severity = severity; }
}

class DiagnosticRelatedInformation {
    constructor(location, message) { this.location = location; this.message = message; }
}

class DocumentSymbol {
    constructor(name, detail, kind, range, selectionRange) {
        Object.assign(this, { name, detail, kind, range, selectionRange });
    }
}

class DocumentLink {
    constructor(range, target) { this.range = range; this.target = target; }
}

class ThemeColor {
    constructor(id) { this.id = id; }
}

class ProcessExecution {
    constructor(process, args, options) { Object.assign(this, { process, args, options }); }
}

class Task {
    constructor(definition, scope, name, source, execution, problemMatchers) {
        Object.assign(this, {
            definition, scope, name, source, execution,
            problemMatchers: Array.isArray(problemMatchers) ? problemMatchers : [problemMatchers],
        });
    }
}

class DebugAdapterExecutable {
    constructor(command, args, options) { Object.assign(this, { command, args, options }); }
}

class Disposable {
    constructor(fn) { this._fn = fn; this.disposed = false; }
    dispose() { if (!this.disposed) { this.disposed = true; this._fn?.(); } }
    static from(...items) { return new Disposable(() => items.forEach(i => i?.dispose?.())); }
}

function makeEmitter() {
    const listeners = [];
    const register = fn => {
        listeners.push(fn);
        return new Disposable(() => {
            const idx = listeners.indexOf(fn);
            if (idx >= 0) listeners.splice(idx, 1);
        });
    };
    register.fire = (...args) => listeners.slice().forEach(fn => fn(...args));
    return register;
}

function createMockVscode(initial = {}) {
    const events = {
        activeEditor: makeEmitter(),
        diagChange: makeEmitter(),
        trustGrant: makeEmitter(),
        openDoc: makeEmitter(),
        saveDoc: makeEmitter(),
        changeDoc: makeEmitter(),
        closeDoc: makeEmitter(),
        changeConfig: makeEmitter(),
        changeFolders: makeEmitter(),
    };
    const watchers = [];
    const commands = new Map();
    const providers = {
        symbols: [],
        links: [],
        tasks: [],
        debugConfigs: [],
        dapFactories: [],
    };
    const diagStore = new Map();
    const statusItems = new Map();
    const warnings = [];
    const errors = [];
    const quickPicks = [];
    const executedTasks = [];
    const outputLines = [];
    let outputShown = 0;

    const configValues = { ...(initial.config || {}) };
    const textDocuments = [...(initial.textDocuments || [])];
    const workspaceFolders = [...(initial.workspaceFolders || [])];

    const mock = {
        Position, Range, Location, Diagnostic, DiagnosticRelatedInformation,
        DocumentSymbol, DocumentLink, ThemeColor, ProcessExecution, Task,
        DebugAdapterExecutable, Disposable,
        StatusBarAlignment: { Left: 1, Right: 2 },
        DiagnosticSeverity: { Error: 0, Warning: 1, Information: 2, Hint: 3 },
        FileType: { Unknown: 0, File: 1, Directory: 2, SymbolicLink: 64 },
        SymbolKind: { Function: 11, Struct: 22, Enum: 9, Variable: 12, Constant: 13, Interface: 10, Namespace: 2, TypeParameter: 25 },
        TaskScope: { Global: 1, Workspace: 2 },
        TaskGroup: { Build: 'build' },
        TaskRevealKind: { Always: 1 },
        TaskPanelKind: { Dedicated: 2 },
        DebugConfigurationProviderTriggerKind: { Initial: 1, Dynamic: 2 },
        Uri: {
            file: p => makeUri(path.resolve(p), 'file'),
            parse: s => makeUri(s.replace(/^file:\/\//, ''), 'file'),
        },
        window: {
            activeTextEditor: initial.activeDoc ? { document: initial.activeDoc } : undefined,
            createOutputChannel: () => ({
                appendLine: line => outputLines.push(line),
                show: () => { outputShown++; },
                dispose: () => {},
            }),
            createStatusBarItem: (id) => {
                const item = {
                    id, visible: false,
                    show() { this.visible = true; },
                    hide() { this.visible = false; },
                    dispose() {},
                };
                statusItems.set(id, item);
                return item;
            },
            showWarningMessage: async msg => { warnings.push(msg); },
            showErrorMessage: async msg => { errors.push(msg); },
            showQuickPick: async (items, opts) => { quickPicks.push({ items, opts }); },
            onDidChangeActiveTextEditor: events.activeEditor,
        },
        languages: {
            createDiagnosticCollection: () => ({
                clear: () => diagStore.clear(),
                set: entries => {
                    diagStore.clear();
                    for (const [uri, items] of entries) diagStore.set(uri.fsPath, items);
                },
                dispose: () => {},
            }),
            getDiagnostics: () => [...diagStore.entries()].map(([p, items]) => [makeUri(p), items]),
            onDidChangeDiagnostics: events.diagChange,
            registerDocumentSymbolProvider: (_sel, prov) => {
                providers.symbols.push(prov);
                return new Disposable(() => {});
            },
            registerDocumentLinkProvider: (_sel, prov) => {
                providers.links.push(prov);
                return new Disposable(() => {});
            },
        },
        workspace: {
            isTrusted: initial.isTrusted ?? true,
            workspaceFolders,
            textDocuments,
            getWorkspaceFolder: uri => workspaceFolders.find(f => uri.fsPath.startsWith(f.uri.fsPath)),
            getConfiguration: () => ({
                get: (key, def) => (key in configValues ? configValues[key] : def),
            }),
            openTextDocument: async uri => {
                const existing = textDocuments.find(d => d.uri.fsPath === uri.fsPath);
                if (existing) return existing;
                if (fs.existsSync(uri.fsPath)) return makeDoc(uri.fsPath, fs.readFileSync(uri.fsPath, 'utf8'));
                throw new Error('missing');
            },
            createFileSystemWatcher: () => {
                const w = {
                    onDidCreate: makeEmitter(),
                    onDidChange: makeEmitter(),
                    onDidDelete: makeEmitter(),
                    dispose: () => {},
                };
                watchers.push(w);
                return w;
            },
            fs: {
                readFile: async uri => fs.readFileSync(uri.fsPath),
                stat: async uri => {
                    const st = fs.statSync(uri.fsPath);
                    return {
                        mtime: st.mtimeMs,
                        type: st.isDirectory() ? 2 : 1,
                    };
                },
            },
            onDidGrantWorkspaceTrust: events.trustGrant,
            onDidOpenTextDocument: events.openDoc,
            onDidSaveTextDocument: events.saveDoc,
            onDidChangeTextDocument: events.changeDoc,
            onDidCloseTextDocument: events.closeDoc,
            onDidChangeConfiguration: events.changeConfig,
            onDidChangeWorkspaceFolders: events.changeFolders,
        },
        commands: {
            registerCommand: (id, fn) => {
                commands.set(id, fn);
                return new Disposable(() => commands.delete(id));
            },
        },
        tasks: {
            registerTaskProvider: (_type, prov) => {
                providers.tasks.push(prov);
                return new Disposable(() => {});
            },
            executeTask: async task => { executedTasks.push(task); },
        },
        debug: {
            registerDebugConfigurationProvider: (_type, prov, trigger) => {
                providers.debugConfigs.push({ prov, trigger });
                return new Disposable(() => {});
            },
            registerDebugAdapterDescriptorFactory: (_type, fac) => {
                providers.dapFactories.push(fac);
                return new Disposable(() => {});
            },
        },
        _state: {
            events, watchers, commands, providers, diagStore, statusItems,
            warnings, errors, quickPicks, executedTasks, outputLines,
            getOutputShown: () => outputShown,
            configValues, textDocuments, workspaceFolders,
        },
    };
    return mock;
}

function withMockedExtension(mockVscode, clientBehavior, fn, entry = '../src/extension') {
    const extPath = require.resolve(entry);
    delete require.cache[extPath];
    const origLoad = Module._load;
    const mockLc = {
        TransportKind: { stdio: 0 },
        LanguageClient: class MockLanguageClient {
            constructor(id, name, serverOptions, clientOptions) {
                this.id = id;
                this.name = name;
                this.serverOptions = serverOptions;
                this.clientOptions = clientOptions;
                this.stopped = false;
            }
            async start() {
                if (clientBehavior.startError) throw new Error(clientBehavior.startError);
            }
            async stop() {
                this.stopped = true;
                if (clientBehavior.stopError) throw new Error(clientBehavior.stopError);
            }
        },
    };
    Module._load = function (request) {
        if (request === 'vscode') return mockVscode;
        if (request === 'vscode-languageclient/node') return mockLc;
        return origLoad.apply(this, arguments);
    };
    return Promise.resolve()
        .then(() => fn(require(extPath)))
        .finally(() => {
            Module._load = origLoad;
            delete require.cache[extPath];
        });
}

test('debug registrations include DAP and JIT', async () => {
    const mock = createMockVscode({ isTrusted: true, config: { useLanguageServer: false } });
    await withMockedExtension(mock, {}, async ext => {
        const subscriptions = [];
        await ext.activate({ subscriptions });
        try {
            const { debugConfigs, dapFactories } = mock._state.providers;
            const configs = debugConfigs[0].prov.provideDebugConfigurations();
            assert.deepEqual(configs.map(c => [c.name, !!c.noDebug]),
                [['K: Debug', false], ['K: Run with JIT', true]]);
            assert.equal(dapFactories.length, 1);
        } finally {
            await ext.deactivate();
            subscriptions.forEach(s => s.dispose());
        }
    }, process.env.K_VSIX_BUNDLE);
});

async function flush(ms = 120) {
    await new Promise(r => setTimeout(r, ms));
}

async function waitForStatus(item, matches) {
    const deadline = Date.now() + 10000;
    while (!matches(item.text) && Date.now() < deadline) await flush(25);
}

test('config.settings and stdlibDirectories cover workspace, relative PATH, and explicit overrides', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'klang-cfg-'));
    try {
        const fakeBin = path.join(dir, 'bin');
        fs.mkdirSync(fakeBin, { recursive: true });
        const fakeK = path.join(fakeBin, 'my-k-compiler');
        fs.writeFileSync(fakeK, '#!/bin/sh\n');
        const uri = makeUri(path.join(dir, 'app.k'));
        const folder = { uri: makeUri(dir), name: 'ws' };
        const mock = createMockVscode({
            workspaceFolders: [folder],
            config: {
                compilerPath: 'my-k-compiler',
                stdlibPath: 'custom_std',
                checkTimeout: 50,
                checkOnSave: false,
                runArguments: ['--flag'],
            },
        });
        const s = settings(mock, uri, { output: 'out.c' });
        assert.equal(s.cwd, dir);
        assert.equal(s.compiler, 'my-k-compiler');
        assert.equal(s.stdlib, path.join(dir, 'custom_std'));
        assert.equal(s.timeout, 1000);
        assert.equal(s.checkOnSave, false);
        assert.deepEqual(s.runArguments, ['--flag']);
        assert.equal(s.output, path.join(dir, 'out.c'));

        // Relative compiler found via env.PATH
        const dirs = stdlibDirectories(s, { PATH: fakeBin });
        assert.ok(dirs.includes(path.join(dir, 'custom_std')));
        assert.ok(dirs.includes(path.join(fakeBin, 'stdlib')));
        assert.ok(dirs.includes(path.join(dir, 'stdlib')));

        // Missing relative compiler on empty PATH
        const dirsMissing = stdlibDirectories({ ...s, compiler: 'definitely-missing-k' }, { PATH: '' });
        assert.ok(dirsMissing.includes(path.join(dir, 'stdlib')));

        // Fallback without workspaceFolder and default output
        const s2 = settings(createMockVscode(), uri);
        assert.equal(s2.output, path.join(dir, 'app.c'));
        assert.throws(() => argumentsFor('bogus', s2), /Unknown K task action/);
    } finally {
        fs.rmSync(dir, { recursive: true, force: true });
    }
});

test('extension activates in LSP mode, updates status bar, handles commands/tasks/debug, restarts and deactivates', async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'klang-ext-lsp-'));
    const compiler = process.env.K_TEST_COMPILER || path.resolve(__dirname, '../../build/k');
    try {
        const appPath = path.join(dir, 'app.k');
        fs.writeFileSync(appPath, 'fn main() {\n    print(1);\n}\n');
        const doc = makeDoc(appPath, fs.readFileSync(appPath, 'utf8'));
        const folder = { uri: makeUri(dir), name: 'ws' };
        const mock = createMockVscode({
            isTrusted: true,
            workspaceFolders: [folder],
            textDocuments: [doc],
            activeDoc: doc,
            config: {
                compilerPath: compiler,
                stdlibPath: path.resolve(__dirname, '../../stdlib'),
                'useLanguageServer': true,
            },
        });
        await withMockedExtension(mock, {}, async ext => {
        const subs = [];
        const api = await ext.activate({ subscriptions: subs });
        assert.equal(api.server().status, 'running');
        const checkItem = mock._state.statusItems.get('klang.check');
        const runItem = mock._state.statusItems.get('klang.run');
        assert.equal(checkItem.text, '$(check) K');
        assert.equal(runItem.visible, true);

        // LSP diagnostics status bar update with 1 error and 2 errors
        mock._state.diagStore.set(appPath, [
            { source: 'klang', severity: mock.DiagnosticSeverity.Error, message: 'e1' },
        ]);
        mock._state.events.diagChange.fire();
        assert.equal(checkItem.text, '$(error) K: 1 error');
        mock._state.diagStore.set(appPath, [
            { source: 'klang', severity: mock.DiagnosticSeverity.Error, message: 'e1' },
            { source: 'klang', severity: mock.DiagnosticSeverity.Error, message: 'e2' },
        ]);
        mock._state.events.diagChange.fire();
        assert.equal(checkItem.text, '$(error) K: 2 errors');

        // Commands: showOutput, check (in LSP mode -> task), run (with URI and without), build, generateC, showInstantiations
        mock._state.commands.get('klang.showOutput')();
        assert.equal(mock._state.getOutputShown(), 1);
        await mock._state.commands.get('klang.check')();
        await mock._state.commands.get('klang.run')(`file://${appPath}`);
        await mock._state.commands.get('klang.run')();
        await mock._state.commands.get('klang.build')();
        await mock._state.commands.get('klang.generateC')();
        mock._state.commands.get('klang.showInstantiations')('foo', ['foo<i64>']);
        mock._state.commands.get('klang.showInstantiations')('foo', null);
        assert.equal(mock._state.executedTasks.length, 5);
        assert.equal(mock._state.quickPicks.length, 1);

        // TaskProvider: provideTasks (with active K doc, without active K doc using entryFile, and untrusted)
        const taskProv = mock._state.providers.tasks[0];
        assert.equal(taskProv.provideTasks().length, 4);
        mock.window.activeTextEditor = undefined;
        mock._state.configValues.entryFile = 'app.k';
        assert.equal(taskProv.provideTasks().length, 4);
        mock._state.configValues.entryFile = '';
        assert.equal(taskProv.provideTasks().length, 0);

        // TaskProvider: resolveTask (explicit file, active doc, configuredEntry, missing, invalid action, untrusted)
        const rawTask = new Task({ type: 'klang', action: 'run', file: 'app.k' }, folder, 'My Run', 'K', null, []);
        rawTask.group = 'build';
        rawTask.presentationOptions = {};
        rawTask.runOptions = {};
        const resolvedTask = taskProv.resolveTask(rawTask);
        assert.equal(resolvedTask.name, 'My Run');
        assert.deepEqual(resolvedTask.problemMatchers, ['$klang']);

        mock.window.activeTextEditor = { document: doc };
        const activeTask = new Task({ type: 'klang', action: 'check' }, folder, 'Check', 'K', null, ['$custom']);
        assert.deepEqual(taskProv.resolveTask(activeTask).problemMatchers, ['$custom']);
        const badTask = new Task({ type: 'klang', action: 'unknown' }, folder, 'Bad', 'K', null, []);
        assert.equal(taskProv.resolveTask(badTask), undefined);
        mock.window.activeTextEditor = undefined;
        mock._state.configValues.entryFile = 'app.k';
        assert.ok(taskProv.resolveTask(activeTask));
        mock._state.configValues.entryFile = '';
        assert.equal(taskProv.resolveTask(activeTask), undefined);

        // DebugConfigurationProvider + DebugAdapterDescriptorFactory
        const dbgProv = mock._state.providers.debugConfigs[0].prov;
        assert.equal(dbgProv.provideDebugConfigurations().length, 2);
        assert.equal(dbgProv.resolveDebugConfiguration(folder, {}).name, 'K: Debug');
        assert.equal(dbgProv.resolveDebugConfiguration(folder, { noDebug: true }).noDebug, true);

        // Invalid request != launch
        assert.equal(await dbgProv.resolveDebugConfigurationWithSubstitutedVariables(folder, { request: 'attach' }), undefined);
        // Relative program without folder or active file
        assert.equal(await dbgProv.resolveDebugConfigurationWithSubstitutedVariables(undefined, { request: 'launch', program: 'rel.k' }), undefined);
        // Missing program & no active file
        assert.equal(await dbgProv.resolveDebugConfigurationWithSubstitutedVariables(folder, { request: 'launch' }), undefined);
        // Launch with active K doc + dirty doc save + noDebug true + noDebug false
        mock.window.activeTextEditor = { document: doc };
        doc.isDirty = true;
        const dbgCfg = await dbgProv.resolveDebugConfigurationWithSubstitutedVariables(folder, { request: 'launch' });
        assert.equal(dbgCfg.program, appPath);
        assert.equal(doc.isDirty, false);
        assert.equal(await dbgProv.resolveDebugConfigurationWithSubstitutedVariables(folder, { request: 'launch', program: 'app.k', noDebug: true }), undefined);
        // Dirty save refusal aborts launch
        doc.isDirty = true;
        const origSave = doc.save;
        doc.save = async () => false;
        assert.equal(await dbgProv.resolveDebugConfigurationWithSubstitutedVariables(folder, { request: 'launch', program: appPath }), undefined);
        doc.save = origSave;
        doc.isDirty = false;

        // DebugAdapterDescriptorFactory (with program, without program, with lldbDapPath)
        const dapFac = mock._state.providers.dapFactories[0];
        const desc1 = dapFac.createDebugAdapterDescriptor({
            configuration: { program: appPath, lldbDapPath: '/usr/bin/lldb-dap' },
            workspaceFolder: folder,
        });
        assert.ok(desc1.args.includes('dap'));
        assert.ok(desc1.args.includes('--stdlib'));
        assert.ok(desc1.args.includes('--lldb-dap'));
        const desc2 = dapFac.createDebugAdapterDescriptor({ configuration: {}, workspaceFolder: undefined });
        assert.equal(desc2.args[0], 'dap');

        // Restart server command & same-setup no-op decide
        await mock._state.commands.get('klang.restartServer')();
        assert.equal(api.server().status, 'running');
        mock._state.events.changeConfig.fire({ affectsConfiguration: s => s === 'other' });
        mock._state.events.changeConfig.fire({ affectsConfiguration: s => s === 'klang' });
        mock._state.events.changeFolders.fire();
        mock._state.events.activeEditor.fire();

        // Untrusted workspace hides status bar and blocks commands/tasks/debug
        mock.workspace.isTrusted = false;
        mock._state.events.activeEditor.fire();
        assert.equal(checkItem.visible, false);
        assert.equal(runItem.visible, false);
        assert.equal(taskProv.provideTasks().length, 0);
        assert.equal(taskProv.resolveTask(activeTask), undefined);
        assert.equal(await dbgProv.resolveDebugConfigurationWithSubstitutedVariables(folder, { request: 'launch' }), undefined);
        await mock._state.commands.get('klang.check')();
        assert.ok(mock._state.warnings.some(w => w.includes('Trust this workspace')));

        // Grant trust again
        mock.workspace.isTrusted = true;
        mock._state.events.trustGrant.fire();
        await flush(150);

        await ext.deactivate();
        subs.forEach(s => s.dispose());
        });
    } finally {
        await fs.promises.rm(dir, { recursive: true, force: true, maxRetries: 5 });
    }
});

test('extension falls back to check-on-save when LSP start fails or is disabled, exercising symbols, links, diagnostics, watcher and errors', async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'klang-ext-fb-'));
    const compiler = process.env.K_TEST_COMPILER || path.resolve(__dirname, '../../build/k');
    try {
        const helperPath = path.join(dir, 'helper.k');
        const okPath = path.join(dir, 'ok.k');
        const badPath = path.join(dir, 'bad.k');
        const warnPath = path.join(dir, 'warn.k');
        fs.writeFileSync(helperPath, 'fn help() -> i64 { return 1; }\n');
        fs.writeFileSync(okPath, 'import helper;\nfn main() { print(help()); }\n');
        fs.writeFileSync(badPath, 'fn main() {\n    let x: i32 = "oops";\n}\n');
        fs.writeFileSync(warnPath, 'fn main() {\n    let x: i64 = 1;\n    let y: i64 = x as i64;\n    print(y);\n}\n');

        const okDoc = makeDoc(okPath, fs.readFileSync(okPath, 'utf8'));
        const badDoc = makeDoc(badPath, fs.readFileSync(badPath, 'utf8'));
        const folder = { uri: makeUri(dir), name: 'ws' };

        // 1) Server start throws -> automatic fallback to check-on-save
        const mock = createMockVscode({
            isTrusted: true,
            workspaceFolders: [folder],
            textDocuments: [okDoc],
            activeDoc: okDoc,
            config: {
                compilerPath: compiler,
                stdlibPath: path.resolve(__dirname, '../../stdlib'),
                'useLanguageServer': true,
                checkOnSave: true,
            },
        });
        await withMockedExtension(mock, { startError: 'boom', stopError: 'stop-err' }, async ext => {
        const subs = [];
        const api = await ext.activate({ subscriptions: subs });
        assert.equal(api.server().status, 'off');
        assert.ok(mock._state.warnings.some(w => w.includes('did not start')));

        // Wait for initial check of ok.k to finish
        const checkItem = mock._state.statusItems.get('klang.check');
        await waitForStatus(checkItem, text => text === '$(check) K');
        assert.equal(checkItem.text, '$(check) K');

        // DocumentSymbolProvider & DocumentLinkProvider (normal + cancelled token)
        const symProv = mock._state.providers.symbols[0];
        const syms = symProv.provideDocumentSymbols(okDoc);
        assert.ok(syms.some(s => s.name === 'main'));
        const linkProv = mock._state.providers.links[0];
        const links = await linkProv.provideDocumentLinks(okDoc, { isCancellationRequested: false });
        assert.equal(links.length, 1);
        assert.equal(links[0].target.fsPath, helperPath);
        const cancelledLinks = await linkProv.provideDocumentLinks(okDoc, { isCancellationRequested: true });
        assert.deepEqual(cancelledLinks, []);

        // Edit marks stale; save rechecks; watcher events fire
        mock._state.events.changeDoc.fire({ document: okDoc, contentChanges: [{ text: ' ' }] });
        await flush(50);
        assert.ok(checkItem.text.includes('(stale)'));
        mock._state.events.saveDoc.fire(okDoc);
        await flush(300);
        const w = mock._state.watchers.at(-1);
        fs.utimesSync(okPath, new Date(Date.now() + 5000), new Date(Date.now() + 5000));
        await w.onDidChange.fire(okDoc.uri);
        await w.onDidDelete.fire(makeUri(path.join(dir, 'deleted.k')));

        // Open bad.k & explicitly run klang.check in fallback mode -> error diagnostics + status bar
        mock._state.textDocuments.push(badDoc);
        mock.window.activeTextEditor = { document: badDoc };
        mock._state.events.openDoc.fire(badDoc);
        await mock._state.commands.get('klang.check')();
        await waitForStatus(checkItem, text => text.includes('error'));
        assert.ok(checkItem.text.includes('error'));

        // Warning-only file (warning severity + no error)
        const warnDoc = makeDoc(warnPath, fs.readFileSync(warnPath, 'utf8'));
        mock._state.textDocuments.push(warnDoc);
        mock.window.activeTextEditor = { document: warnDoc };
        await mock._state.commands.get('klang.check')();
        await flush(400);

        // Fake compiler without --diagnostics json exercises text diagnostic parsing & range fallback (lines 150-153)
        if (process.platform !== 'win32') {
            const fakeTextCc = path.join(dir, 'fake-k.sh');
            fs.writeFileSync(fakeTextCc,
                '#!/bin/sh\n'
                + 'for a in "$@"; do\n'
                + '  if [ "$a" = "--diagnostics" ]; then echo "unknown option: --diagnostics" >&2; exit 1; fi\n'
                + 'done\n'
                + `echo "${badPath}:2: error: type mismatch" >&2\n`
                + 'exit 1\n',
                { mode: 0o755 },
            );
            mock._state.configValues.compilerPath = fakeTextCc;
            mock._state.configValues.useLanguageServer = false;
            mock.window.activeTextEditor = { document: badDoc };
            mock._state.events.changeConfig.fire({ affectsConfiguration: s => s === 'klang' });
            await flush(250);
            await mock._state.commands.get('klang.check')();
            await flush(250);
        }

        // Missing compiler -> ENOENT problem warning + status bar warningBackground
        mock._state.configValues.compilerPath = path.join(dir, 'nonexistent-k-bin');
        mock._state.configValues.useLanguageServer = false;
        mock._state.events.changeConfig.fire({ affectsConfiguration: s => s === 'klang' });
        await waitForStatus(checkItem, text => text.includes('Compiler Not Found'));
        assert.ok(checkItem.text.includes('Compiler Not Found'));
        assert.ok(mock._state.warnings.some(m => m.includes('K compiler not found')));

        // Close document + untitled save refusal + non-klang doc
        mock._state.events.closeDoc.fire(badDoc);
        const untitled = makeDoc(path.join(dir, 'u.k'), 'fn main() {}', {
            scheme: 'untitled', isUntitled: true, save: async () => false,
        });
        mock.window.activeTextEditor = { document: untitled };
        await mock._state.commands.get('klang.check')();
        const plain = makeDoc(path.join(dir, 'a.txt'), 'hi', { languageId: 'plaintext' });
        mock.window.activeTextEditor = { document: plain };
        await mock._state.commands.get('klang.check')();

        // Opening a K file without workspace folders triggers decide()
        mock._state.workspaceFolders.length = 0;
        mock._state.events.openDoc.fire(okDoc);
        await flush(100);

        subs.forEach(s => s.dispose());
        await ext.deactivate();
        });
    } finally {
        await fs.promises.rm(dir, { recursive: true, force: true, maxRetries: 5 });
    }
});

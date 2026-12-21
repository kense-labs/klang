'use strict';

const assert = require('node:assert/strict');
const vscode = require('vscode');
const { publisher, name } = require('../../vscode/package.json');

async function run() {
    const rust = process.env.K_PERF_EDITOR_LANGUAGE === 'rust';
    const count = Number(process.env.K_PERF_EDITOR_REPLIES);
    const folder = vscode.workspace.workspaceFolders[0];
    const uri = vscode.Uri.joinPath(folder.uri, rust ? 'src/main.rs' : 'main.k');
    const doc = await vscode.workspace.openTextDocument(uri);
    await vscode.window.showTextDocument(doc);
    const extension = vscode.extensions.getExtension(rust ? 'rust-lang.rust-analyzer' : `${publisher}.${name}`);
    assert.ok(extension);
    await extension.activate();
    const position = new vscode.Position(1, doc.lineAt(1).text.indexOf('target(') + 1);
    const hover = () => vscode.commands.executeCommand('vscode.executeHoverProvider', uri, position);
    const hasTarget = result => result?.some(entry => entry.contents.some(markup =>
        String(markup.value ?? markup).includes('target')));
    const deadline = Date.now() + 25000;
    while (!hasTarget(await hover())) {
        assert.ok(Date.now() < deadline, 'language server did not become ready');
        await new Promise(resolve => setTimeout(resolve, 75));
    }
    for (let i = 0; i < count; i++) {
        if (i % 2 === 0) {
            const got = await vscode.commands.executeCommand('vscode.executeDefinitionProvider', uri, position);
            assert.ok(got.some(d => (d.uri || d.targetUri).toString() === uri.toString()), JSON.stringify(got));
        } else {
            const got = await hover();
            assert.ok(hasTarget(got), JSON.stringify(got));
        }
    }
    console.log(`MODULE_PERF_EDITOR_OK ${count}`);
}

module.exports = { run };

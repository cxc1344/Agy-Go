import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createBridgeServer } from './server.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));

async function startServer({ withFakeAgy = false } = {}) {
  const temporary = await fs.mkdtemp(path.join(os.tmpdir(), 'agy-go-bridge-test-'));
  const workspaceRoot = path.join(temporary, 'workspace');
  await fs.mkdir(workspaceRoot);
  let agyPath = path.join(temporary, 'missing-agy');
  if (withFakeAgy) {
    agyPath = path.join(temporary, 'fake-agy');
    const source = `#!/usr/bin/env node
const fs = require('node:fs');
const path = require('node:path');
const readline = require('node:readline');
const args = process.argv.slice(2);
const conversationIndex = args.indexOf('--conversation');
const conversationId = conversationIndex >= 0 ? args[conversationIndex + 1] : 'fake-conversation-1';
fs.appendFileSync(path.join(process.cwd(), '.fake-agy-invocations'), JSON.stringify(args) + '\\n');
const write = (value) => process.stdout.write(JSON.stringify(value) + '\\n');
write({ event: 'init', conversation_id: conversationId, init: { cwd: process.cwd(), permission_mode: 'request-review', tools: ['run_command'] } });
let turn = 0;
const rl = readline.createInterface({ input: process.stdin });
rl.on('line', (line) => {
  const input = JSON.parse(line);
  const text = input.message.content;
  const index = ++turn;
  write({ event: 'step_update', step_update: { conversation_id: conversationId, step_index: index * 10, step_type: 'user_input', state: 'DONE' } });
  write({ event: 'step_update', step_update: { conversation_id: conversationId, step_index: index * 10 + 1, step_type: 'agent_response', state: 'ACTIVE', text_delta: 'FAKE:' } });
  setTimeout(() => {
    if (text.includes('tool')) {
      write({ event: 'step_update', step_update: { conversation_id: conversationId, step_index: index * 10 + 2, step_type: 'tool', tool_name: 'run_command', state: 'DONE', tool_info: { name: 'run_command', parameters: { CommandLine: 'printf fake' }, output: 'fake' } } });
    }
    write({ event: 'step_update', step_update: { conversation_id: conversationId, step_index: index * 10 + 3, step_type: 'agent_response', state: 'DONE', text_delta: text } });
    write({ event: 'result', result: { conversation_id: conversationId, status: 'SUCCESS', response: 'FAKE:' + text, duration_seconds: 0.02, num_turns: turn, usage: { total_tokens: 7 } } });
  }, 40);
});
process.on('SIGTERM', () => process.exit(0));
process.on('SIGINT', () => process.exit(0));
`;
    await fs.writeFile(agyPath, source, { mode: 0o755 });
  }
  const server = createBridgeServer({ workspaceRoot, dataDir: path.join(temporary, 'data'), agyPath });
  await server.agyReady;
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  return {
    server,
    base,
    workspaceRoot,
    async close() {
      server.loginTerminal.stop();
      await server.sessionManager.dispose();
      await new Promise((resolve) => server.close(resolve));
      await fs.rm(temporary, { recursive: true, force: true });
    },
  };
}

async function jsonRequest(url, options = {}) {
  const response = await fetch(url, {
    ...options,
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
  });
  const body = await response.json();
  return { response, body };
}

async function waitForTurn(base, sessionId, turnId = null) {
  for (let attempt = 0; attempt < 100; attempt++) {
    const { body } = await jsonRequest(`${base}/agy-go/v1/sessions/${sessionId}`);
    const done = body.events.find((event) => event.type === 'turn.done' && (!turnId || event.turnId === turnId));
    if (done) return { snapshot: body, done };
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
  throw new Error('Timed out waiting for fake agy result');
}

test('MCP JSON-RPC tools and workspace escape protection', async () => {
  const context = await startServer();
  const { base } = context;
  try {
    const list = await jsonRequest(`${base}/agy-go/v1/mcp/rpc`, {
      method: 'POST',
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/list' }),
    });
    assert.equal(list.body.result.tools.length, 3);

    await fs.writeFile(path.join(context.workspaceRoot, 'proof.txt'), 'real file');
    const call = await jsonRequest(`${base}/agy-go/v1/mcp/rpc`, {
      method: 'POST',
      body: JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: 'fs.read_file', arguments: { path: 'proof.txt' } } }),
    });
    assert.equal(call.body.result.content, 'real file');

    const escape = await jsonRequest(`${base}/agy-go/v1/mcp/rpc`, {
      method: 'POST',
      body: JSON.stringify({ jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'fs.read_file', arguments: { path: '../../../etc/passwd' } } }),
    });
    assert.match(escape.body.error.message, /escapes workspace root/);

    const outside = path.join(path.dirname(context.workspaceRoot), 'outside.txt');
    await fs.writeFile(outside, 'must not leak');
    await fs.symlink(outside, path.join(context.workspaceRoot, 'linked-secret.txt'));
    const symlinkEscape = await jsonRequest(`${base}/agy-go/v1/mcp/rpc`, {
      method: 'POST',
      body: JSON.stringify({ jsonrpc: '2.0', id: 4, method: 'tools/call', params: { name: 'fs.read_file', arguments: { path: 'linked-secret.txt' } } }),
    });
    assert.match(symlinkEscape.body.error.message, /symbolic link/);

    const crossSite = await jsonRequest(`${base}/agy-go/v1/health`, { headers: { Origin: 'https://example.invalid' } });
    assert.equal(crossSite.response.status, 403);
    assert.equal(crossSite.body.error, 'local_client_required');
  } finally {
    await context.close();
  }
});

test('official stream-json events drive real chat, tools, dedupe, and busy rejection', async () => {
  const context = await startServer({ withFakeAgy: true });
  const { base } = context;
  try {
    const health = await jsonRequest(`${base}/agy-go/v1/health`);
    assert.equal(health.body.ready, true);

    const created = await jsonRequest(`${base}/agy-go/v1/sessions`, {
      method: 'POST', body: JSON.stringify({ title: '协议测试' }),
    });
    const sessionId = created.body.session.id;
    const first = await jsonRequest(`${base}/agy-go/v1/sessions/${sessionId}/prompts`, {
      method: 'POST', body: JSON.stringify({ text: 'run tool now', clientRequestId: 'request-1' }),
    });
    assert.equal(first.response.status, 202);

    const duplicate = await jsonRequest(`${base}/agy-go/v1/sessions/${sessionId}/prompts`, {
      method: 'POST', body: JSON.stringify({ text: 'run tool now', clientRequestId: 'request-1' }),
    });
    assert.equal(duplicate.body.turnId, first.body.turnId);
    assert.equal(duplicate.body.duplicate, true);

    const busy = await jsonRequest(`${base}/agy-go/v1/sessions/${sessionId}/prompts`, {
      method: 'POST', body: JSON.stringify({ text: 'second while busy' }),
    });
    assert.equal(busy.response.status, 409);

    const { snapshot } = await waitForTurn(base, sessionId);
    const types = snapshot.events.map((event) => event.type);
    assert.ok(types.includes('message.user'));
    assert.ok(types.includes('message.delta'));
    assert.ok(types.includes('tool.status'));
    assert.ok(types.includes('turn.done'));
    const deltas = snapshot.events.filter((event) => event.type === 'message.delta').map((event) => event.text).join('');
    assert.equal(deltas, 'FAKE:run tool now');
    assert.equal(snapshot.session.conversationId, 'fake-conversation-1');
    assert.deepEqual(snapshot.events.map((event) => event.seq), snapshot.events.map((_, index) => index + 1));
  } finally {
    await context.close();
  }
});

test('SSE snapshot resumes after a sequence and persisted conversation resumes after bridge restart', async () => {
  const first = await startServer({ withFakeAgy: true });
  let sessionId;
  try {
    const created = await jsonRequest(`${first.base}/agy-go/v1/sessions`, {
      method: 'POST', body: JSON.stringify({ title: '恢复测试' }),
    });
    sessionId = created.body.session.id;
    await jsonRequest(`${first.base}/agy-go/v1/sessions/${sessionId}/prompts`, {
      method: 'POST', body: JSON.stringify({ text: 'first turn' }),
    });
    await waitForTurn(first.base, sessionId);

    const controller = new AbortController();
    const response = await fetch(`${first.base}/agy-go/v1/sessions/${sessionId}/events?after=2`, { signal: controller.signal });
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let raw = '';
    while (!raw.includes('\n\n')) {
      const { value, done } = await reader.read();
      if (done) break;
      raw += decoder.decode(value, { stream: true });
    }
    controller.abort();
    assert.match(raw, /event: snapshot/);
    const dataLine = raw.split('\n').find((line) => line.startsWith('data: '));
    const snapshot = JSON.parse(dataLine.slice(6));
    assert.ok(snapshot.events.every((event) => event.seq > 2));

  } finally {
    const dataDir = first.server.sessionManager.dataDir;
    const workspaceRoot = first.workspaceRoot;
    const agyPath = first.server.sessionManager.agyPath;
    first.server.loginTerminal.stop();
    await first.server.sessionManager.dispose();
    await new Promise((resolve) => first.server.close(resolve));

    const second = createBridgeServer({ workspaceRoot, dataDir, agyPath });
    await second.agyReady;
    await new Promise((resolve) => second.listen(0, '127.0.0.1', resolve));
    const base = `http://127.0.0.1:${second.address().port}`;
    try {
      const restored = await jsonRequest(`${base}/agy-go/v1/sessions/${sessionId}`);
      assert.equal(restored.body.session.conversationId, 'fake-conversation-1');
      assert.ok(restored.body.events.length > 0);
      const secondTurn = await jsonRequest(`${base}/agy-go/v1/sessions/${sessionId}/prompts`, {
        method: 'POST', body: JSON.stringify({ text: 'second turn' }),
      });
      await waitForTurn(base, sessionId, secondTurn.body.turnId);
      const invocations = (await fs.readFile(path.join(workspaceRoot, '.fake-agy-invocations'), 'utf8'))
        .trim().split('\n').map(JSON.parse);
      assert.ok(invocations.at(-1).includes('--conversation'), JSON.stringify(invocations));
      assert.ok(invocations.at(-1).includes('fake-conversation-1'));
    } finally {
      second.loginTerminal.stop();
      await second.sessionManager.dispose();
      await new Promise((resolve) => second.close(resolve));
      await fs.rm(path.dirname(dataDir), { recursive: true, force: true });
    }
  }
});


import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { createBridgeServer } from './server.mjs';

test('agy-go-bridge real JSON-RPC 2.0 MCP tools/list and tools/call', async () => {
  const ws = path.resolve(path.dirname(new URL(import.meta.url).pathname));
  const server = createBridgeServer({ workspaceRoot: ws });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const base = `http://127.0.0.1:${port}`;

  try {
    const listRes = await fetch(`${base}/agy-go/v1/mcp/rpc`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/list' }),
    });
    const listJson = await listRes.json();
    assert.equal(listJson.result.tools.length, 3);

    const callRes = await fetch(`${base}/agy-go/v1/mcp/rpc`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: 'fs.list_dir', arguments: { path: '.' } } }),
    });
    const callJson = await callRes.json();
    assert.ok(callJson.result.entries.some((e) => e.name === 'server.mjs'));

    const escapeRes = await fetch(`${base}/agy-go/v1/mcp/rpc`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'fs.read_file', arguments: { path: '../../../etc/passwd' } } }),
    });
    const escapeJson = await escapeRes.json();
    assert.ok(escapeJson.error.message.includes('escapes workspace root'));
  } finally {
    server.close();
  }
});

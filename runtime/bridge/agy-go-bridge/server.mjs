import http from 'node:http';
import fs from 'node:fs/promises';
import path from 'node:path';

const MCP_TOOLS = [
  {
    name: 'fs.list_dir',
    description: 'List files and subdirectories inside the configured workspace root.',
    inputSchema: { type: 'object', properties: { path: { type: 'string' } } },
  },
  {
    name: 'fs.read_file',
    description: 'Read a UTF-8 text file inside the workspace root (max 200 lines).',
    inputSchema: { type: 'object', properties: { path: { type: 'string' }, maxLines: { type: 'number' } }, required: ['path'] },
  },
  {
    name: 'runtime.status',
    description: 'Return live Node/bridge runtime memory and uptime metrics.',
    inputSchema: { type: 'object', properties: {} },
  },
];

function safeResolve(workspaceRoot, relPath = '.') {
  const root = path.resolve(workspaceRoot);
  const target = path.resolve(root, relPath);
  if (target !== root && !target.startsWith(root + path.sep)) {
    throw new Error('Path escapes workspace root');
  }
  return target;
}

async function callMcpTool(workspaceRoot, name, args = {}) {
  if (name === 'fs.list_dir') {
    const dir = safeResolve(workspaceRoot, args.path || '.');
    const entries = await fs.readdir(dir, { withFileTypes: true });
    return {
      path: args.path || '.',
      entries: entries.map((e) => ({ name: e.name, kind: e.isDirectory() ? 'dir' : 'file' })),
      count: entries.length,
    };
  }
  if (name === 'fs.read_file') {
    const filePath = safeResolve(workspaceRoot, args.path);
    const raw = await fs.readFile(filePath, 'utf8');
    const limit = Math.min(Number(args.maxLines || 80), 200);
    const lines = raw.split(/\r?\n/);
    return { path: args.path, totalLines: lines.length, content: lines.slice(0, limit).join('\n') };
  }
  if (name === 'runtime.status') {
    return {
      pid: process.pid,
      node: process.version,
      uptimeSec: Math.round(process.uptime()),
      rssMb: Math.round(process.memoryUsage().rss / 1024 / 1024),
    };
  }
  throw new Error(`Unknown MCP tool: ${name}`);
}

export function createBridgeServer({ workspaceRoot = process.cwd() } = {}) {
  const reviews = new Map();

  function sendJson(res, code, payload) {
    res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify(payload));
  }

  function readBody(req) {
    return new Promise((resolve, reject) => {
      let raw = '';
      req.on('data', (c) => { raw += c; });
      req.on('end', () => {
        try { resolve(JSON.parse(raw || '{}')); } catch (err) { reject(err); }
      });
    });
  }

  return http.createServer(async (req, res) => {
    const url = new URL(req.url || '/', 'http://127.0.0.1');

    if (req.method === 'GET' && url.pathname === '/agy-go/v1/health') {
      return sendJson(res, 200, { ok: true, service: 'agy-go-bridge', mcpProtocol: '2025-03-26' });
    }

    if (req.method === 'POST' && url.pathname === '/agy-go/v1/mcp/rpc') {
      try {
        const rpc = await readBody(req);
        const id = rpc.id ?? null;
        if (rpc.method === 'tools/list') {
          return sendJson(res, 200, { jsonrpc: '2.0', id, result: { tools: MCP_TOOLS } });
        }
        if (rpc.method === 'tools/call') {
          const result = await callMcpTool(workspaceRoot, rpc.params?.name, rpc.params?.arguments || {});
          return sendJson(res, 200, { jsonrpc: '2.0', id, result });
        }
        return sendJson(res, 200, { jsonrpc: '2.0', id, error: { code: -32601, message: `Method not found: ${rpc.method}` } });
      } catch (err) {
        return sendJson(res, 200, { jsonrpc: '2.0', id: null, error: { code: -32000, message: err.message } });
      }
    }

    const reviewMatch = url.pathname.match(/^\/agy-go\/v1\/artifacts\/([^/]+)\/review$/);
    if (req.method === 'POST' && reviewMatch) {
      try {
        const body = await readBody(req);
        const record = { artifactId: reviewMatch[1], decision: body.decision || 'approve', comment: body.comment || '' };
        reviews.set(record.artifactId, record);
        return sendJson(res, 200, { ok: true, review: record });
      } catch {
        return sendJson(res, 400, { ok: false, error: 'invalid_json' });
      }
    }

    return sendJson(res, 404, { ok: false, error: 'not_found', path: url.pathname });
  });
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const port = Number(process.env.AGY_BRIDGE_PORT || 4080);
  const host = process.env.AGY_BRIDGE_HOST || '127.0.0.1';
  createBridgeServer().listen(port, host, () => {
    console.log(`[agy-go-bridge] listening on http://${host}:${port} (MCP JSON-RPC 2.0 ready)`);
  });
}

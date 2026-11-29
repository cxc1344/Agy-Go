import http from 'node:http';
import fs from 'node:fs/promises';
import path from 'node:path';
import { AgySessionManager, redactDiagnostic } from './session_manager.mjs';
import { OfficialLoginTerminal } from './terminal_manager.mjs';

const MCP_TOOLS = [
  {
    name: 'fs.list_dir',
    description: 'List files and subdirectories inside the configured workspace root.',
    inputSchema: { type: 'object', properties: { path: { type: 'string' } } },
  },
  {
    name: 'fs.read_file',
    description: 'Read a UTF-8 text file inside the configured workspace root (max 200 lines).',
    inputSchema: { type: 'object', properties: { path: { type: 'string' }, maxLines: { type: 'number' } }, required: ['path'] },
  },
  {
    name: 'runtime.status',
    description: 'Return live Node/bridge runtime memory and uptime metrics.',
    inputSchema: { type: 'object', properties: {} },
  },
];

async function safeResolve(workspaceRoot, relPath = '.') {
  const root = path.resolve(workspaceRoot);
  const target = path.resolve(root, relPath);
  if (target !== root && !target.startsWith(root + path.sep)) {
    throw new Error('Path escapes workspace root');
  }
  const [realRoot, realTarget] = await Promise.all([fs.realpath(root), fs.realpath(target)]);
  if (realTarget !== realRoot && !realTarget.startsWith(realRoot + path.sep)) {
    throw new Error('Path escapes workspace root through a symbolic link');
  }
  return realTarget;
}

async function callMcpTool(workspaceRoot, name, args = {}) {
  if (name === 'fs.list_dir') {
    const dir = await safeResolve(workspaceRoot, args.path || '.');
    const entries = await fs.readdir(dir, { withFileTypes: true });
    return {
      path: args.path || '.',
      entries: entries.map((entry) => ({ name: entry.name, kind: entry.isDirectory() ? 'dir' : 'file' })),
      count: entries.length,
    };
  }
  if (name === 'fs.read_file') {
    const filePath = await safeResolve(workspaceRoot, args.path);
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

function sendJson(res, code, payload) {
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  });
  res.end(JSON.stringify(payload));
}

function sendEvent(res, event, payload) {
  if (payload?.seq) res.write(`id: ${payload.seq}\n`);
  res.write(`event: ${event}\ndata: ${JSON.stringify(payload)}\n\n`);
}

function followEvents(req, res, { snapshot, subscribe }) {
  res.writeHead(200, {
    'Content-Type': 'text/event-stream; charset=utf-8',
    'Cache-Control': 'no-cache, no-store',
    Connection: 'keep-alive',
    'X-Accel-Buffering': 'no',
  });
  res.flushHeaders?.();
  // Subscribe first and buffer until the snapshot is flushed. This closes the
  // snapshot/subscribe gap without allowing a live event to overtake recovery.
  const pending = [];
  let snapshotSent = false;
  const unsubscribe = subscribe((event) => {
    if (!snapshotSent) pending.push(event);
    else sendEvent(res, 'event', event);
  });
  sendEvent(res, 'snapshot', snapshot());
  snapshotSent = true;
  for (const event of pending) sendEvent(res, 'event', event);
  const heartbeat = setInterval(() => res.write(': keepalive\n\n'), 15000);
  req.on('close', () => {
    clearInterval(heartbeat);
    unsubscribe();
  });
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.setEncoding('utf8');
    req.on('data', (chunk) => {
      raw += chunk;
      if (Buffer.byteLength(raw, 'utf8') > 1024 * 1024) {
        const error = new Error('Request body exceeds 1 MiB');
        error.statusCode = 413;
        reject(error);
        req.destroy();
      }
    });
    req.on('end', () => {
      try { resolve(JSON.parse(raw || '{}')); } catch (error) { reject(error); }
    });
    req.on('error', reject);
  });
}

export function createBridgeServer({
  workspaceRoot = process.env.AGY_WORKSPACE || '/root/workspace',
  dataDir,
  agyPath,
  installCommand,
  bootstrapAgy = false,
} = {}) {
  const manager = new AgySessionManager({ workspaceRoot, dataDir, agyPath, installCommand });
  const terminal = new OfficialLoginTerminal({ workspaceRoot, agyPath: manager.resolvedAgy || agyPath || process.env.AGY_CLI_PATH || 'agy' });
  const ready = manager.init();

  const server = http.createServer(async (req, res) => {
    const url = new URL(req.url || '/', 'http://127.0.0.1');
    try {
      await ready;

      const expectedHosts = new Set([`127.0.0.1:${server.address()?.port}`, `localhost:${server.address()?.port}`, `[::1]:${server.address()?.port}`]);
      if (!expectedHosts.has(req.headers.host || '') || req.headers.origin !== undefined) {
        return sendJson(res, 403, { ok: false, error: 'local_client_required' });
      }

      if (req.method === 'GET' && url.pathname === '/agy-go/v1/health') {
        const health = await manager.health();
        return sendJson(res, 200, {
          ok: true,
          ready: health.ready,
          service: 'agy-go-bridge',
          protocolVersion: 1,
          mcpProtocol: '2025-03-26',
          node: process.version,
          ...health,
        });
      }

      if (req.method === 'GET' && url.pathname === '/agy-go/v1/sessions') {
        return sendJson(res, 200, { sessions: manager.list() });
      }

      if (req.method === 'POST' && url.pathname === '/agy-go/v1/sessions') {
        const body = await readBody(req);
        const session = await manager.create(body);
        return sendJson(res, 201, { session });
      }

      const eventsMatch = url.pathname.match(/^\/agy-go\/v1\/sessions\/([a-f0-9-]+)\/events$/);
      if (req.method === 'GET' && eventsMatch) {
        const id = eventsMatch[1];
        const after = Number(url.searchParams.get('after') || 0);
        manager.requireSession(id);
        return followEvents(req, res, {
          snapshot: () => manager.snapshot(id, { after, limit: 4000 }),
          subscribe: (listener) => manager.subscribe(id, listener),
        });
      }

      const sessionMatch = url.pathname.match(/^\/agy-go\/v1\/sessions\/([a-f0-9-]+)$/);
      if (req.method === 'GET' && sessionMatch) {
        return sendJson(res, 200, manager.snapshot(sessionMatch[1], {
          after: Number(url.searchParams.get('after') || 0),
          limit: Number(url.searchParams.get('limit') || 1000),
        }));
      }

      const promptMatch = url.pathname.match(/^\/agy-go\/v1\/sessions\/([a-f0-9-]+)\/prompts$/);
      if (req.method === 'POST' && promptMatch) {
        const body = await readBody(req);
        const accepted = await manager.sendPrompt(promptMatch[1], body.text, body.clientRequestId || '');
        return sendJson(res, accepted.duplicate ? 200 : 202, accepted);
      }

      const cancelMatch = url.pathname.match(/^\/agy-go\/v1\/sessions\/([a-f0-9-]+)\/cancel$/);
      if (req.method === 'POST' && cancelMatch) {
        return sendJson(res, 200, await manager.cancel(cancelMatch[1]));
      }

      if (req.method === 'POST' && url.pathname === '/agy-go/v1/login-terminal/start') {
        await manager.ensureAgy();
        return sendJson(res, 200, await terminal.start());
      }

      if (req.method === 'GET' && url.pathname === '/agy-go/v1/login-terminal/events') {
        return followEvents(req, res, {
          snapshot: () => terminal.snapshot(),
          subscribe: (listener) => terminal.subscribe(listener),
        });
      }

      if (req.method === 'POST' && url.pathname === '/agy-go/v1/login-terminal/input') {
        const body = await readBody(req);
        return sendJson(res, 200, terminal.input(body.data));
      }

      if (req.method === 'POST' && url.pathname === '/agy-go/v1/login-terminal/stop') {
        terminal.stop();
        return sendJson(res, 200, { ok: true });
      }

      if (req.method === 'POST' && url.pathname === '/agy-go/v1/mcp/rpc') {
        const rpc = await readBody(req);
        const id = rpc.id ?? null;
        if (rpc.method === 'tools/list') {
          return sendJson(res, 200, { jsonrpc: '2.0', id, result: { tools: MCP_TOOLS } });
        }
        if (rpc.method === 'tools/call') {
          try {
            const result = await callMcpTool(workspaceRoot, rpc.params?.name, rpc.params?.arguments || {});
            return sendJson(res, 200, { jsonrpc: '2.0', id, result });
          } catch (error) {
            return sendJson(res, 200, { jsonrpc: '2.0', id, error: { code: -32000, message: redactDiagnostic(error.message) } });
          }
        }
        return sendJson(res, 200, { jsonrpc: '2.0', id, error: { code: -32601, message: `Method not found: ${rpc.method}` } });
      }

      const reviewMatch = url.pathname.match(/^\/agy-go\/v1\/artifacts\/([^/]+)\/review$/);
      if (req.method === 'POST' && reviewMatch) {
        const body = await readBody(req);
        const review = {
          artifactId: reviewMatch[1],
          decision: body.decision || 'approve',
          comment: String(body.comment || '').slice(0, 4000),
        };
        return sendJson(res, 200, { ok: true, review });
      }

      if (req.method === 'POST' && url.pathname === '/agy-go/v1/shutdown') {
        sendJson(res, 200, { ok: true });
        res.once('finish', () => {
          terminal.stop();
          manager.dispose().finally(() => process.exit(0));
        });
        return;
      }

      return sendJson(res, 404, { ok: false, error: 'not_found', path: url.pathname });
    } catch (error) {
      const status = Number(error.statusCode || (error instanceof SyntaxError ? 400 : 500));
      return sendJson(res, status, {
        ok: false,
        error: error.code || 'bridge_error',
        message: redactDiagnostic(error.message),
      });
    }
  });

  server.sessionManager = manager;
  server.loginTerminal = terminal;
  server.agyReady = ready;
  server.bootstrapPromise = ready.then(() => {
    if (bootstrapAgy) return manager.ensureAgy().catch(() => null);
    return null;
  });
  return server;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const port = Number(process.env.AGY_BRIDGE_PORT || 4080);
  const host = process.env.AGY_BRIDGE_HOST || '127.0.0.1';
  if (host !== '127.0.0.1' && host !== '::1') {
    throw new Error('Agy-Go bridge is loopback-only; refusing a non-local listen address');
  }
  const server = createBridgeServer({ bootstrapAgy: true });
  await server.agyReady;
  server.listen(port, host, () => {
    console.log(`[agy-go-bridge] listening on http://${host}:${port}; official agy stream-json protocol ready`);
  });
  const shutdown = () => {
    server.loginTerminal.stop();
    server.sessionManager.dispose().finally(() => server.close(() => process.exit(0)));
    setTimeout(() => process.exit(1), 5000).unref();
  };
  process.once('SIGTERM', shutdown);
  process.once('SIGINT', shutdown);
}

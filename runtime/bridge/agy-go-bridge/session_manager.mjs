import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import fs from 'node:fs/promises';
import { constants as fsConstants } from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const MAX_EVENTS_IN_MEMORY = 4000;
const MAX_DIAGNOSTIC = 2000;
const MAX_TOOL_FIELD = 6000;

export function redactDiagnostic(value) {
  return String(value ?? '')
    .replace(/((?:access[_-]?token|refresh[_-]?token|id[_-]?token|authorization|api[_-]?key)["'\s:=]+)[^\s,"'}]+/gi, '$1[REDACTED]')
    .replace(/Bearer\s+[A-Za-z0-9._~+/=-]+/gi, 'Bearer [REDACTED]')
    .slice(0, MAX_DIAGNOSTIC);
}

function publicSession(session) {
  return {
    id: session.id,
    conversationId: session.conversationId,
    title: session.title,
    status: session.status,
    createdAt: session.createdAt,
    updatedAt: session.updatedAt,
    lastError: session.lastError || null,
  };
}

function trimmed(value, max = MAX_TOOL_FIELD) {
  if (typeof value !== 'string') return value;
  return value.length > max ? `${value.slice(0, max)}\n…[truncated]` : value;
}

function publicToolInfo(info) {
  if (!info || typeof info !== 'object') return null;
  return {
    name: trimmed(info.name, 200),
    parameters: info.parameters && typeof info.parameters === 'object'
      ? Object.fromEntries(Object.entries(info.parameters).map(([k, v]) => [k, typeof v === 'string' ? trimmed(v) : v]))
      : info.parameters,
    output: trimmed(info.output),
    error: info.error ? { type: trimmed(info.error.type, 200), message: redactDiagnostic(info.error.message) } : undefined,
  };
}

async function executableOnPath(name, envPath = process.env.PATH || '') {
  if (name.includes(path.sep)) {
    try {
      await fs.access(name, fsConstants.X_OK);
      return name;
    } catch {
      return null;
    }
  }
  for (const dir of envPath.split(path.delimiter)) {
    if (!dir) continue;
    const candidate = path.join(dir, name);
    try {
      await fs.access(candidate, fsConstants.X_OK);
      return candidate;
    } catch {
      // Keep looking.
    }
  }
  return null;
}

/**
 * Owns official `agy --input-format stream-json --output-format stream-json`
 * child processes. Only loopback session metadata and display events are kept;
 * Google credentials remain exclusively in the official CLI home directory.
 */
export class AgySessionManager {
  constructor({
    workspaceRoot = process.cwd(),
    dataDir = process.env.AGY_GO_DATA_DIR || path.join(os.homedir(), '.agy-go'),
    agyPath = process.env.AGY_CLI_PATH || 'agy',
    installCommand = process.env.AGY_INSTALL_COMMAND || '/opt/agy-go/install-agy-cli.sh',
  } = {}) {
    this.workspaceRoot = path.resolve(workspaceRoot);
    this.dataDir = path.resolve(dataDir);
    this.eventDir = path.join(this.dataDir, 'events');
    this.sessionFile = path.join(this.dataDir, 'sessions.json');
    this.agyPath = agyPath;
    this.installCommand = installCommand;
    this.sessions = new Map();
    this.resolvedAgy = null;
    this.bootstrap = { state: 'idle', message: '' };
    this.bootstrapPromise = null;
    this.metadataWriteChain = Promise.resolve();
    this.closed = false;
  }

  async init() {
    await fs.mkdir(this.eventDir, { recursive: true, mode: 0o700 });
    await fs.mkdir(this.workspaceRoot, { recursive: true });
    let rows = [];
    try {
      rows = JSON.parse(await fs.readFile(this.sessionFile, 'utf8'));
      if (!Array.isArray(rows)) rows = [];
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
    }
    for (const row of rows) {
      if (!row || typeof row.id !== 'string') continue;
      const session = {
        ...row,
        status: row.status === 'running' ? 'interrupted' : (row.status || 'idle'),
        process: null,
        subscribers: new Set(),
        events: [],
        seq: 0,
        currentTurn: null,
        recentRequests: new Map(),
        writeChain: Promise.resolve(),
      };
      try {
        const raw = await fs.readFile(this.eventFile(session.id), 'utf8');
        for (const line of raw.split('\n')) {
          if (!line.trim()) continue;
          const event = JSON.parse(line);
          if (Number.isSafeInteger(event.seq)) {
            session.events.push(event);
            session.seq = Math.max(session.seq, event.seq);
          }
        }
      } catch (error) {
        if (error.code !== 'ENOENT') throw error;
      }
      if (session.events.length > MAX_EVENTS_IN_MEMORY) {
        session.events = session.events.slice(-MAX_EVENTS_IN_MEMORY);
      }
      this.sessions.set(session.id, session);
    }
    this.resolvedAgy = await executableOnPath(this.agyPath);
  }

  eventFile(id) {
    if (!/^[a-f0-9-]{36}$/.test(id)) throw new Error('Invalid session id');
    return path.join(this.eventDir, `${id}.ndjson`);
  }

  list() {
    return [...this.sessions.values()]
      .map(publicSession)
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  }

  requireSession(id) {
    const session = this.sessions.get(id);
    if (!session) {
      const error = new Error('Session not found');
      error.statusCode = 404;
      throw error;
    }
    return session;
  }

  snapshot(id, { after = 0, limit = 1000 } = {}) {
    const session = this.requireSession(id);
    const safeAfter = Math.max(0, Number(after) || 0);
    const safeLimit = Math.min(Math.max(Number(limit) || 1000, 1), MAX_EVENTS_IN_MEMORY);
    const available = session.events.filter((event) => event.seq > safeAfter);
    const events = available.slice(0, safeLimit);
    return {
      session: publicSession(session),
      events,
      latestSeq: session.seq,
      hasMore: available.length > events.length,
    };
  }

  subscribe(id, listener) {
    const session = this.requireSession(id);
    session.subscribers.add(listener);
    return () => session.subscribers.delete(listener);
  }

  async create({ title = '' } = {}) {
    const timestamp = new Date().toISOString();
    const session = {
      id: randomUUID(),
      conversationId: null,
      title: String(title || '').trim().slice(0, 120) || '新建任务',
      status: 'idle',
      createdAt: timestamp,
      updatedAt: timestamp,
      lastError: null,
      process: null,
      subscribers: new Set(),
      events: [],
      seq: 0,
      currentTurn: null,
      recentRequests: new Map(),
      writeChain: Promise.resolve(),
    };
    this.sessions.set(session.id, session);
    await this.persistSessions();
    this.emit(session, 'session.created', { title: session.title });
    return publicSession(session);
  }

  persistSessions() {
    const write = async () => {
      const payload = JSON.stringify(this.list(), null, 2);
      const temporary = `${this.sessionFile}.tmp`;
      await fs.writeFile(temporary, payload, { mode: 0o600 });
      await fs.rename(temporary, this.sessionFile);
    };
    this.metadataWriteChain = this.metadataWriteChain.then(write, write);
    return this.metadataWriteChain;
  }

  emit(session, type, payload = {}) {
    const event = {
      seq: ++session.seq,
      sessionId: session.id,
      type,
      timestamp: new Date().toISOString(),
      ...payload,
    };
    session.events.push(event);
    if (session.events.length > MAX_EVENTS_IN_MEMORY) session.events.shift();
    for (const listener of [...session.subscribers]) {
      try { listener(event); } catch { /* A disconnected SSE client must not kill the engine. */ }
    }
    session.writeChain = session.writeChain.then(async () => {
      await fs.appendFile(this.eventFile(session.id), `${JSON.stringify(event)}\n`, { mode: 0o600 });
    }).catch((error) => {
      console.error(`[agy-go-bridge] event persistence failed: ${redactDiagnostic(error.message)}`);
    });
    return event;
  }

  async health() {
    this.resolvedAgy = await executableOnPath(this.agyPath);
    return {
      ready: Boolean(this.resolvedAgy),
      agyAvailable: Boolean(this.resolvedAgy),
      agyPath: this.resolvedAgy ? this.agyPath : null,
      bootstrap: this.bootstrap,
      activeSessions: [...this.sessions.values()].filter((session) => session.process).length,
    };
  }

  async ensureAgy() {
    this.resolvedAgy = await executableOnPath(this.agyPath);
    if (this.resolvedAgy) {
      this.bootstrap = { state: 'ready', message: 'Official agy CLI is available' };
      return this.resolvedAgy;
    }
    if (this.bootstrapPromise) return this.bootstrapPromise;
    this.bootstrap = { state: 'installing', message: 'Running the official Antigravity CLI installer' };
    this.bootstrapPromise = new Promise((resolve, reject) => {
      const child = spawn(this.installCommand, [], {
        cwd: this.workspaceRoot,
        env: this.cleanEnv(),
        stdio: ['ignore', 'pipe', 'pipe'],
      });
      let tail = '';
      const collect = (chunk) => {
        tail = redactDiagnostic(`${tail}${chunk.toString('utf8')}`).slice(-MAX_DIAGNOSTIC);
      };
      child.stdout.on('data', collect);
      child.stderr.on('data', collect);
      child.once('error', reject);
      child.once('exit', async (code) => {
        if (code !== 0) return reject(new Error(`Official agy installer exited with ${code}: ${tail}`));
        this.resolvedAgy = await executableOnPath(this.agyPath);
        if (!this.resolvedAgy) return reject(new Error(`Official installer completed but agy was not found on PATH: ${tail}`));
        resolve(this.resolvedAgy);
      });
    }).then((binary) => {
      this.bootstrap = { state: 'ready', message: 'Official agy CLI is available' };
      return binary;
    }).catch((error) => {
      this.bootstrap = { state: 'error', message: redactDiagnostic(error.message) };
      throw error;
    }).finally(() => {
      this.bootstrapPromise = null;
    });
    return this.bootstrapPromise;
  }

  cleanEnv() {
    return {
      HOME: process.env.HOME || os.homedir(),
      PATH: process.env.PATH || '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
      LANG: process.env.LANG || 'C.UTF-8',
      NO_COLOR: '1',
      TERM: 'dumb',
    };
  }

  async sendPrompt(id, text, clientRequestId = '') {
    const session = this.requireSession(id);
    const prompt = String(text || '').trim();
    if (!prompt) {
      const error = new Error('Prompt is empty');
      error.statusCode = 400;
      throw error;
    }
    if (Buffer.byteLength(prompt, 'utf8') > 65536) {
      const error = new Error('Prompt exceeds 64 KiB');
      error.statusCode = 413;
      throw error;
    }
    if (clientRequestId && session.recentRequests.has(clientRequestId)) {
      return { sessionId: id, turnId: session.recentRequests.get(clientRequestId), duplicate: true };
    }
    if (session.currentTurn) {
      const error = new Error('A turn is already running');
      error.statusCode = 409;
      error.code = 'turn_busy';
      throw error;
    }
    const binary = await this.ensureAgy();
    await this.ensureProcess(session, binary);
    const turnId = randomUUID();
    const turn = { id: turnId, delta: '', done: false };
    session.currentTurn = turn;
    session.status = 'running';
    session.lastError = null;
    session.updatedAt = new Date().toISOString();
    if (clientRequestId) {
      session.recentRequests.set(clientRequestId, turnId);
      if (session.recentRequests.size > 100) {
        session.recentRequests.delete(session.recentRequests.keys().next().value);
      }
    }
    this.emit(session, 'message.user', { turnId, text: prompt });
    this.emit(session, 'turn.status', { turnId, status: 'running' });
    await this.persistSessions();
    const input = JSON.stringify({ event: 'user', message: { content: prompt } });
    session.process.stdin.write(`${input}\n`, 'utf8', (error) => {
      if (error && session.currentTurn?.id === turnId && !turn.done) {
        this.finishTurn(session, { status: 'ERROR', error: error.message });
      }
    });
    return { sessionId: id, turnId, duplicate: false };
  }

  async ensureProcess(session, binary) {
    if (session.process) return;
    const args = [];
    if (session.conversationId) args.push('--conversation', session.conversationId);
    args.push('--input-format', 'stream-json', '--output-format', 'stream-json');
    const child = spawn(binary, args, {
      cwd: this.workspaceRoot,
      env: this.cleanEnv(),
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    session.process = child;
    let stdoutBuffer = '';
    let stderrBuffer = '';
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', (chunk) => {
      stdoutBuffer += chunk;
      while (stdoutBuffer.includes('\n')) {
        const index = stdoutBuffer.indexOf('\n');
        const line = stdoutBuffer.slice(0, index).trim();
        stdoutBuffer = stdoutBuffer.slice(index + 1);
        if (line) this.handleEngineLine(session, line);
      }
    });
    child.stderr.setEncoding('utf8');
    child.stderr.on('data', (chunk) => {
      stderrBuffer = `${stderrBuffer}${chunk}`.slice(-16384);
      const lines = stderrBuffer.split(/\r?\n/);
      stderrBuffer = lines.pop() || '';
      for (const line of lines) this.handleDiagnostic(session, line);
    });
    child.once('error', (error) => {
      this.handleDiagnostic(session, error.message);
      if (session.currentTurn && !session.currentTurn.done) {
        this.finishTurn(session, { status: 'ERROR', error: error.message });
      }
    });
    child.once('exit', (code, signal) => {
      if (session.process === child) session.process = null;
      if (session.currentTurn && !session.currentTurn.done) {
        this.finishTurn(session, {
          status: 'INTERRUPTED',
          error: `agy exited before result (code=${code ?? 'null'}, signal=${signal ?? 'null'})`,
        });
      } else if (!this.closed && code !== 0) {
        session.status = 'error';
        session.lastError = `agy exited with code ${code}`;
        this.emit(session, 'engine.exit', { code, signal: signal || null });
      }
      this.persistSessions().catch(() => {});
    });
  }

  handleEngineLine(session, line) {
    let event;
    try {
      event = JSON.parse(line);
    } catch {
      return this.handleDiagnostic(session, `Non-JSON agy stdout: ${line}`);
    }
    if (event.event === 'init') {
      const conversationId = event.conversation_id || session.conversationId;
      session.conversationId = conversationId || null;
      this.emit(session, 'engine.init', {
        conversationId: session.conversationId,
        cwd: event.init?.cwd,
        permissionMode: event.init?.permission_mode,
      });
      this.persistSessions().catch(() => {});
      return;
    }
    if (event.event === 'step_update') {
      const step = event.step_update || {};
      session.conversationId = step.conversation_id || session.conversationId;
      const turnId = session.currentTurn?.id || null;
      if (typeof step.text_delta === 'string' && step.text_delta) {
        if (session.currentTurn) session.currentTurn.delta += step.text_delta;
        this.emit(session, 'message.delta', {
          turnId,
          stepIndex: step.step_index,
          state: step.state,
          text: step.text_delta,
        });
      } else if (step.step_type === 'tool') {
        this.emit(session, 'tool.status', {
          turnId,
          stepIndex: step.step_index,
          state: step.state,
          toolName: step.tool_name || step.tool_info?.name || 'tool',
          toolInfo: publicToolInfo(step.tool_info),
        });
      } else if (step.step_type !== 'checkpoint' && step.step_type !== 'user_input') {
        this.emit(session, 'step.status', {
          turnId,
          stepIndex: step.step_index,
          stepType: step.step_type,
          state: step.state,
        });
      }
      return;
    }
    if (event.event === 'result') {
      const result = event.result || {};
      session.conversationId = result.conversation_id || session.conversationId;
      if (session.currentTurn && !session.currentTurn.delta && result.response) {
        session.currentTurn.delta = result.response;
        this.emit(session, 'message.delta', {
          turnId: session.currentTurn.id,
          stepIndex: null,
          state: 'DONE',
          text: result.response,
        });
      }
      this.finishTurn(session, result);
    }
  }

  handleDiagnostic(session, line) {
    const message = redactDiagnostic(line);
    if (!message.trim()) return;
    const authRequired = /authentication required|sign[ -]?in|not authenticated|unauthorized/i.test(message);
    this.emit(session, authRequired ? 'auth.required' : 'engine.diagnostic', { message });
    if (authRequired) session.lastError = 'Official agy authentication is required';
  }

  finishTurn(session, result) {
    const turn = session.currentTurn;
    if (!turn || turn.done) return;
    turn.done = true;
    const status = result.status || 'ERROR';
    const error = result.error ? redactDiagnostic(result.error) : null;
    session.status = status === 'SUCCESS' ? 'idle' : 'error';
    session.lastError = error;
    session.updatedAt = new Date().toISOString();
    this.emit(session, 'turn.done', {
      turnId: turn.id,
      status,
      error,
      conversationId: session.conversationId,
      durationSeconds: result.duration_seconds,
      usage: result.usage,
    });
    session.currentTurn = null;
    this.persistSessions().catch(() => {});
  }

  async cancel(id) {
    const session = this.requireSession(id);
    const child = session.process;
    if (session.currentTurn && !session.currentTurn.done) {
      this.finishTurn(session, { status: 'CANCELED', error: 'Canceled by user' });
    }
    if (child) {
      const exited = new Promise((resolve) => child.once('exit', resolve));
      child.kill('SIGINT');
      await Promise.race([exited, new Promise((resolve) => setTimeout(resolve, 1500))]);
      if (session.process === child && child.exitCode === null && child.signalCode === null) {
        child.kill('SIGTERM');
      }
      if (session.process === child) session.process = null;
    }
    return { ok: true };
  }

  async dispose() {
    this.closed = true;
    const children = [...this.sessions.values()].map((session) => session.process).filter(Boolean);
    for (const child of children) child.kill('SIGTERM');
    await Promise.all(children.map((child) => new Promise((resolve) => {
      if (child.exitCode !== null || child.signalCode !== null) return resolve();
      child.once('exit', resolve);
      setTimeout(resolve, 1000).unref();
    })));
    await this.metadataWriteChain.catch(() => {});
    await Promise.all([...this.sessions.values()].map((session) => session.writeChain));
  }
}

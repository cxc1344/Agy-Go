import { spawn } from 'node:child_process';
import os from 'node:os';

/**
 * A single fixed-command pseudo-terminal for the official interactive `agy`
 * sign-in flow. It never accepts an arbitrary shell command and never writes
 * terminal contents to disk.
 */
export class OfficialLoginTerminal {
  constructor({ workspaceRoot = process.cwd(), agyPath = 'agy' } = {}) {
    this.workspaceRoot = workspaceRoot;
    this.agyPath = agyPath;
    this.child = null;
    this.seq = 0;
    this.buffer = [];
    this.subscribers = new Set();
  }

  status() {
    return { running: Boolean(this.child), latestSeq: this.seq };
  }

  emit(type, data = {}) {
    const event = { seq: ++this.seq, type, timestamp: new Date().toISOString(), ...data };
    this.buffer.push(event);
    if (this.buffer.length > 500) this.buffer.shift();
    for (const listener of [...this.subscribers]) {
      try { listener(event); } catch { /* disconnected client */ }
    }
  }

  async start() {
    if (this.child) return this.status();
    const env = {
      HOME: process.env.HOME || os.homedir(),
      PATH: process.env.PATH || '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
      LANG: process.env.LANG || 'C.UTF-8',
      TERM: 'xterm-256color',
      COLUMNS: '110',
      LINES: '32',
    };
    // util-linux `script` allocates the pseudo-terminal required by the
    // official interactive CLI. No shell command is accepted from the client.
    this.child = spawn('script', ['-q', '-f', '-e', '-c', this.agyPath, '/dev/null'], {
      cwd: this.workspaceRoot,
      env,
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    this.emit('terminal.status', { status: 'running' });
    const forward = (chunk) => this.emit('terminal.output', { data: chunk.toString('utf8') });
    this.child.stdout.on('data', forward);
    this.child.stderr.on('data', forward);
    this.child.once('error', (error) => {
      this.emit('terminal.status', { status: 'error', message: error.message });
      this.child = null;
    });
    this.child.once('exit', (code, signal) => {
      this.emit('terminal.status', { status: 'exited', code, signal: signal || null });
      this.child = null;
    });
    return this.status();
  }

  input(data) {
    if (!this.child?.stdin?.writable) throw new Error('Login terminal is not running');
    const value = String(data || '');
    if (Buffer.byteLength(value, 'utf8') > 16384) throw new Error('Terminal input is too large');
    this.child.stdin.write(value);
    return { ok: true };
  }

  subscribe(listener) {
    this.subscribers.add(listener);
    return () => this.subscribers.delete(listener);
  }

  snapshot() {
    return { ...this.status(), events: this.buffer };
  }

  stop() {
    if (this.child) this.child.kill('SIGHUP');
  }
}

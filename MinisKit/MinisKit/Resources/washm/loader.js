// Lumo Shell loader — 不依赖 washm.js 的 xterm 渲染
// 每条命令重新实例化 wasm（WASI 的 _start 只能调一次）
(function () {
'use strict';

const E = {
  OK: 0, BADF: 8, EXIST: 20, INVAL: 28, IO: 29, ISDIR: 31,
  NOENT: 44, NOTDIR: 54, NOTEMPTY: 55, PERM: 63
};
const OFLAGS = { CREAT: 1, DIRECTORY: 2, EXCL: 4, TRUNC: 8 };
const FD_BOOT = 20251219;

// ---------- 内存文件系统（跨命令保留）----------
const FS = new Map();
['/', '/dev', '/tmp', '/home', '/root', '/work'].forEach(p =>
  FS.set(p, { dir: true, data: new Uint8Array(0) }));
FS.set('/dev/null', { dir: false, data: new Uint8Array(0) });

let wasmBytes = null;
let curCmd = 'true';
let outBuf = '';
let errBuf = '';
let curInstance = null;
let fds = new Map();
let nextFd = 4;

// ---------- 工具 ----------
function mem() { return new Uint8Array(curInstance.exports.memory.buffer); }
function dv() { return new DataView(curInstance.exports.memory.buffer); }
function r32(p) { return dv().getUint32(p, true); }
function w32(p, v) { dv().setUint32(p, v, true); }
function w64(p, v) { dv().setBigUint64(p, BigInt(v), true); }
function rd(p, n) { return new TextDecoder().decode(mem().slice(p, p + n)); }
function enc(s) { return new TextEncoder().encode(s); }

function norm(p) {
  if (!p) return '/';
  const src = p.startsWith('/') ? p : ('/' + p);
  const parts = [];
  for (const seg of src.split('/')) {
    if (!seg || seg === '.') continue;
    if (seg === '..') parts.pop();
    else parts.push(seg);
  }
  return '/' + parts.join('/');
}
function parentOf(p) {
  if (p === '/') return '/';
  const i = p.lastIndexOf('/');
  return i <= 0 ? '/' : p.slice(0, i);
}
function resolve(dirfd, rel) {
  if (rel.startsWith('/')) return norm(rel);
  let base = '/';
  const e = fds.get(dirfd);
  if (e && e.path) base = e.path;
  return norm(base + '/' + rel);
}
function fillStat(p, path) {
  mem().fill(0, p, p + 64);
  const e = FS.get(path);
  if (!e) return E.NOENT;
  mem()[p + 16] = e.dir ? 3 : 4;
  w64(p + 24, e.dir ? 0 : e.data.length);
  const now = BigInt(Date.now()) * 1000000n;
  dv().setBigUint64(p + 32, now, true);
  dv().setBigUint64(p + 40, now, true);
  dv().setBigUint64(p + 48, now, true);
  return E.OK;
}

// ---------- WASI ----------
function buildImports() {
  const W = {};

  W.fd_write = (fd, iovs, n, out) => {
    if (fd === FD_BOOT) {          // xterm 的 UI 脚本，直接丢弃
      let t = 0;
      for (let i = 0; i < n; i++) {
        const l = r32(iovs + i * 8 + 4);
        t += l;
      }
      w32(out, t);
      return E.OK;
    }
    let total = 0, s = '';
    for (let i = 0; i < n; i++) {
      const ptr = r32(iovs + i * 8);
      const len = r32(iovs + i * 8 + 4);
      if (len) { s += rd(ptr, len); total += len; }
    }
    if (fd === 1) outBuf += s;
    else if (fd === 2) errBuf += s;
    else {
      const e = fds.get(fd);
      if (e && e.path && FS.has(e.path)) {
        const old = FS.get(e.path).data;
        const add = enc(s);
        const m = new Uint8Array(old.length + add.length);
        m.set(old, 0); m.set(add, old.length);
        FS.set(e.path, { dir: false, data: m });
      }
    }
    w32(out, total);
    return E.OK;
  };

  W.fd_read = (fd, iovs, n, out) => {
    if (fd === 0) { w32(out, 0); return E.OK; }
    const e = fds.get(fd);
    if (!e || e.dir) { w32(out, 0); return E.BADF; }
    const data = FS.get(e.path)?.data || new Uint8Array(0);
    let total = 0;
    for (let i = 0; i < n; i++) {
      const ptr = r32(iovs + i * 8);
      const len = r32(iovs + i * 8 + 4);
      const avail = data.length - e.pos;
      const k = Math.max(0, Math.min(len, avail));
      if (k > 0) {
        mem().set(data.slice(e.pos, e.pos + k), ptr);
        e.pos += k; total += k;
      }
      if (k < len) break;
    }
    w32(out, total);
    return E.OK;
  };

  W.fd_close = (fd) => { if (fd > 3) fds.delete(fd); return E.OK; };

  W.fd_seek = (fd, off, whence, out) => {
    const e = fds.get(fd);
    if (!e) return E.BADF;
    const size = FS.get(e.path)?.data.length || 0;
    const o = Number(off);
    let p = whence === 0 ? o : (whence === 1 ? e.pos + o : size + o);
    if (p < 0) p = 0;
    e.pos = p;
    w64(out, p);
    return E.OK;
  };

  W.fd_tell = (fd, out) => {
    const e = fds.get(fd);
    w64(out, e ? e.pos : 0);
    return E.OK;
  };

  W.fd_fdstat_get = (fd, p) => {
    mem().fill(0, p, p + 24);
    const e = fds.get(fd);
    mem()[p] = fd <= 2 ? 2 : (e && e.dir ? 3 : 4);
    dv().setBigUint64(p + 8, 0x1FFFFFFFn, true);
    dv().setBigUint64(p + 16, 0x1FFFFFFFn, true);
    return E.OK;
  };

  W.fd_filestat_get = (fd, p) => {
    if (fd <= 2) {
      mem().fill(0, p, p + 64);
      mem()[p + 16] = 2;
      return E.OK;
    }
    const e = fds.get(fd);
    if (!e) return E.BADF;
    return fillStat(p, e.path);
  };

  W.fd_prestat_get = (fd, p) => {
    if (fd !== 3) return E.BADF;
    mem().fill(0, p, p + 8);
    w32(p + 4, 1);
    return E.OK;
  };

  W.fd_prestat_dir_name = (fd, p, len) => {
    if (fd !== 3) return E.BADF;
    mem().set(enc('/').slice(0, len), p);
    return E.OK;
  };

  W.path_open = (dirfd, oflags, pptr, plen, rights, inh, fdflags, out) => {
    const path = resolve(dirfd, rd(pptr, plen));
    let e = FS.get(path);

    if (oflags & OFLAGS.DIRECTORY) {
      if (!e || !e.dir) return e ? E.NOTDIR : E.NOENT;
      const fd = nextFd++;
      fds.set(fd, { path, dir: true, pos: 0 });
      w32(out, fd);
      return E.OK;
    }
    if (!e) {
      if (!(oflags & OFLAGS.CREAT)) return E.NOENT;
      if (!FS.has(parentOf(path))) return E.NOENT;
      FS.set(path, { dir: false, data: new Uint8Array(0) });
      e = FS.get(path);
    }
    if (e.dir) return E.ISDIR;
    if (oflags & OFLAGS.TRUNC) FS.set(path, { dir: false, data: new Uint8Array(0) });

    const fd = nextFd++;
    fds.set(fd, { path, dir: false, pos: 0 });
    w32(out, fd);
    return E.OK;
  };

  W.path_filestat_get = (dirfd, flags, pptr, plen, out) =>
    fillStat(out, resolve(dirfd, rd(pptr, plen)));

  W.path_create_directory = (dirfd, pptr, plen) => {
    const path = resolve(dirfd, rd(pptr, plen));
    if (FS.has(path)) return E.EXIST;
    if (!FS.has(parentOf(path))) return E.NOENT;
    FS.set(path, { dir: true, data: new Uint8Array(0) });
    return E.OK;
  };

  W.path_remove_directory = (dirfd, pptr, plen) => {
    const path = resolve(dirfd, rd(pptr, plen));
    const e = FS.get(path);
    if (!e) return E.NOENT;
    if (!e.dir) return E.NOTDIR;
    const pre = path === '/' ? '/' : path + '/';
    for (const k of FS.keys()) if (k !== path && k.startsWith(pre)) return E.NOTEMPTY;
    FS.delete(path);
    return E.OK;
  };

  W.path_unlink_file = (dirfd, pptr, plen) => {
    const path = resolve(dirfd, rd(pptr, plen));
    const e = FS.get(path);
    if (!e) return E.NOENT;
    if (e.dir) return E.ISDIR;
    FS.delete(path);
    return E.OK;
  };

  W.path_rename = (f1, p1, l1, f2, p2, l2) => {
    const a = resolve(f1, rd(p1, l1));
    const b = resolve(f2, rd(p2, l2));
    const e = FS.get(a);
    if (!e) return E.NOENT;
    FS.set(b, e);
    FS.delete(a);
    return E.OK;
  };

  W.fd_readdir = (fd, buf, len, cookie, used) => {
    const e = fds.get(fd);
    if (!e || !e.dir) return E.NOTDIR;
    const pre = e.path === '/' ? '/' : e.path + '/';
    const names = [];
    for (const k of FS.keys()) {
      if (k === e.path || !k.startsWith(pre)) continue;
      const rest = k.slice(pre.length);
      if (rest && !rest.includes('/')) names.push({ n: rest, d: FS.get(k).dir });
    }
    names.sort((a, b) => a.n < b.n ? -1 : 1);
    let off = 0;
    for (let i = Number(cookie); i < names.length; i++) {
      const b = enc(names[i].n);
      const rec = 24 + b.length;
      const pad = (8 - (rec % 8)) % 8;
      if (off + rec + pad > len) break;
      const p = buf + off;
      mem().fill(0, p, p + 24);
      w64(p, i + 1);
      w32(p + 16, b.length);
      mem()[p + 20] = names[i].d ? 3 : 4;
      mem().set(b, p + 24);
      off += rec + pad;
    }
    w32(used, off);
    return E.OK;
  };

  W.args_sizes_get = (c, s) => {
    const a = ['washm', '-c', curCmd];
    let t = 0;
    for (const x of a) t += enc(x).length + 1;
    w32(c, a.length); w32(s, t);
    return E.OK;
  };

  W.args_get = (vp, bp) => {
    const a = ['washm', '-c', curCmd];
    let off = 0;
    a.forEach((x, i) => {
      w32(vp + i * 4, bp + off);
      const b = enc(x + '\0');
      mem().set(b, bp + off);
      off += b.length;
    });
    return E.OK;
  };

  W.environ_sizes_get = (c, s) => {
    const env = ['PATH=/usr/local/bin:/usr/bin:/bin', 'HOME=/root',
                 'TERM=dumb', 'LUMO=1'];
    let t = 0;
    for (const x of env) t += enc(x).length + 1;
    w32(c, env.length); w32(s, t);
    return E.OK;
  };

  W.environ_get = (ep, bp) => {
    const env = ['PATH=/usr/local/bin:/usr/bin:/bin', 'HOME=/root',
                 'TERM=dumb', 'LUMO=1'];
    let off = 0;
    env.forEach((x, i) => {
      w32(ep + i * 4, bp + off);
      const b = enc(x + '\0');
      mem().set(b, bp + off);
      off += b.length;
    });
    return E.OK;
  };

  W.random_get = (b, l) => {
    for (let i = 0; i < l; i++) mem()[b + i] = (Math.random() * 256) | 0;
    return E.OK;
  };

  W.clock_time_get = (id, p, o) => {
    w64(o, BigInt(Date.now()) * 1000000n);
    return E.OK;
  };

  W.clock_res_get = (id, o) => { w64(o, 1000000); return E.OK; };
  W.sched_yield = () => E.OK;
  W.poll_oneoff = (a, b, c, d) => { w32(d, 0); return E.OK; };
  W.proc_exit = (code) => { throw { __exit: code }; };

  return { wasi_snapshot_preview1: W };
}

// ---------- 执行 ----------
async function loadWasm() {
  if (wasmBytes) return wasmBytes;
  const r = await fetch('washm.wasm');
  wasmBytes = await r.arrayBuffer();
  return wasmBytes;
}

async function runOnce(cmd) {
  await loadWasm();
  outBuf = '';
  errBuf = '';
  curCmd = cmd;

  const imports = buildImports();
  const { instance } = await WebAssembly.instantiate(wasmBytes, imports);
  curInstance = instance;

  fds = new Map();
  nextFd = 4;
  fds.set(0, { stdin: true });
  fds.set(1, { stdout: true });
  fds.set(2, { stderr: true });
  fds.set(3, { path: '/', dir: true, pos: 0 });

  try {
    if (instance.exports.washm_set_platform) {
      instance.exports.washm_set_platform(1);
    }
    instance.exports._start();
  } catch (e) {
    if (!e || !e.__exit) {
      errBuf += '\n' + (e && e.message ? e.message : String(e));
    }
  }

  const clean = s => s.replace(/\u001b\[[0-9;?]*[A-Za-z]/g, '');
  return (clean(outBuf) + clean(errBuf)).trim();
}

// ---------- 对外接口 ----------
globalThis.LumoShell = {
  ready: false,
  booting: true,
  error: null,

  async init() {
    try {
      await loadWasm();
      this.ready = true;
      this.booting = false;
      return true;
    } catch (e) {
      this.error = String(e && e.message ? e.message : e);
      this.booting = false;
      return false;
    }
  },

  async run(cmd) {
    if (!this.ready) {
      const ok = await this.init();
      if (!ok) return 'error: shell 未就绪 ' + (this.error || '');
    }
    try {
      return await runOnce(cmd);
    } catch (e) {
      return 'error: ' + (e && e.message ? e.message : String(e));
    }
  },

  // 供宿主调用：结果通过 messageHandler 回传，避免 Promise 无法桥接
  async runForHost(cmd, id) {
    let out;
    try {
      out = await this.run(cmd);
    } catch (e) {
      out = 'error: ' + (e && e.message ? e.message : String(e));
    }
    try {
      window.webkit.messageHandlers.shell.postMessage({
        type: 'done', id: id, out: out
      });
    } catch (e) { /* 忽略 */ }
  },

  put(path, text) {
    const p = norm(path);
    const par = parentOf(p);
    if (!FS.has(par)) FS.set(par, { dir: true, data: new Uint8Array(0) });
    FS.set(p, { dir: false, data: enc(text) });
  },

  get(path) {
    const e = FS.get(norm(path));
    return e && !e.dir ? new TextDecoder().decode(e.data) : null;
  },

  list(path) {
    const p = norm(path);
    const pre = p === '/' ? '/' : p + '/';
    const out = [];
    for (const k of FS.keys()) {
      if (k === p || !k.startsWith(pre)) continue;
      const rest = k.slice(pre.length);
      if (rest && !rest.includes('/')) out.push(rest);
    }
    return out.sort();
  },

  reset() {
    FS.clear();
    ['/', '/dev', '/tmp', '/home', '/root', '/work'].forEach(p =>
      FS.set(p, { dir: true, data: new Uint8Array(0) }));
    FS.set('/dev/null', { dir: false, data: new Uint8Array(0) });
  }
};
})();

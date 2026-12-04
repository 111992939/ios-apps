// Lumo Shell — washm.wasm (Rust brush + coreutils) 的浏览器端运行时
// 提供完整 WASI 内存文件系统，命令输出通过 LumoShell.run() 返回

(function () {
'use strict';

const E = {
  OK: 0, BADF: 8, EXIST: 20, INVAL: 28, IO: 29, ISDIR: 31,
  NOENT: 44, NOTDIR: 54, NOTEMPTY: 55, PERM: 63
};

// ---------- 内存文件系统 ----------
const FS = new Map();
FS.set('/', { type: 'dir' });

let cwd = '/';
let instance = null;
let outBuf = [];
let stdinBuf = '';
let stdinPos = 0;

const fds = new Map();
let nextFd = 4;
const PREOPEN = 3;

// ---------- 工具 ----------
function norm(p) {
  if (!p) return cwd;
  const raw = p.startsWith('/') ? p : (cwd === '/' ? '/' + p : cwd + '/' + p);
  const out = [];
  for (const seg of raw.split('/')) {
    if (!seg || seg === '.') continue;
    if (seg === '..') out.pop();
    else out.push(seg);
  }
  return '/' + out.join('/');
}
function parentOf(p) { const i = p.lastIndexOf('/'); return i <= 0 ? '/' : p.slice(0, i); }
function ensureParents(p) {
  const parts = p.split('/').filter(Boolean);
  let cur = '';
  for (let i = 0; i < parts.length - 1; i++) {
    cur += '/' + parts[i];
    if (!FS.has(cur)) FS.set(cur, { type: 'dir' });
  }
}
function enc(s) { return new TextEncoder().encode(s); }
function dec(b) { return new TextDecoder().decode(b); }

function mem() { return new Uint8Array(instance.exports.memory.buffer); }
function dv() { return new DataView(instance.exports.memory.buffer); }
function rU32(p) { return dv().getUint32(p, true); }
function wU32(p, v) { dv().setUint32(p, v, true); }
function wU64(p, v) { dv().setBigUint64(p, BigInt(v), true); }
function readStr(p, n) { return dec(mem().slice(p, p + n)); }

// ---------- WASI ----------
function buildImports() {
  const W = {};

  W.args_sizes_get = (cp, sp) => {
    let size = 0;
    for (const a of ['washm']) size += enc(a).length + 1;
    wU32(cp, 1); wU32(sp, size); return 0;
  };
  W.args_get = (vp, bp) => {
    let p = bp;
    const a = 'washm\0';
    wU32(vp, p);
    mem().set(enc(a), p);
    return 0;
  };
  W.environ_sizes_get = (cp, sp) => {
    const env = ['PATH=/', 'HOME=/', 'TERM=dumb'];
    let size = 0;
    for (const e of env) size += enc(e).length + 1;
    wU32(cp, env.length); wU32(sp, size); return 0;
  };
  W.environ_get = (ep, bp) => {
    const env = ['PATH=/', 'HOME=/', 'TERM=dumb'];
    let p = bp;
    for (let i = 0; i < env.length; i++) {
      const b = enc(env[i] + '\0');
      wU32(ep + i * 4, p);
      mem().set(b, p);
      p += b.length;
    }
    return 0;
  };

  W.fd_write = (fd, iovs, n, out) => {
    let total = 0;
    for (let i = 0; i < n; i++) {
      const ptr = rU32(iovs + i * 8);
      const len = rU32(iovs + i * 8 + 4);
      if (!len) continue;
      const chunk = readStr(ptr, len);
      if (fd === 1 || fd === 2) {
        outBuf.push(chunk);
      } else {
        const e = fds.get(fd);
        const f = e && FS.get(e.path);
        if (f && f.type === 'file') {
          const nb = enc(chunk);
          if (e.append) {
            const m = new Uint8Array(f.data.length + nb.length);
            m.set(f.data); m.set(nb, f.data.length);
            f.data = m;
          } else {
            const end = e.offset + nb.length;
            const size = Math.max(end, f.data.length);
            const m = new Uint8Array(size);
            m.set(f.data);
            m.set(nb, e.offset);
            f.data = m;
            e.offset = end;
          }
        }
      }
      total += len;
    }
    wU32(out, total);
    return 0;
  };

  W.fd_read = (fd, iovs, n, out) => {
    if (fd === 0) {
      const b = enc(stdinBuf);
      let total = 0;
      for (let i = 0; i < n; i++) {
        const ptr = rU32(iovs + i * 8);
        const len = rU32(iovs + i * 8 + 4);
        const avail = b.length - stdinPos;
        const k = Math.max(0, Math.min(len, avail));
        if (k > 0) {
          mem().set(b.slice(stdinPos, stdinPos + k), ptr);
          stdinPos += k; total += k;
        }
        if (k < len) break;
      }
      wU32(out, total);
      return 0;
    }
    const e = fds.get(fd);
    if (!e) { wU32(out, 0); return E.BADF; }
    const f = FS.get(e.path);
    if (!f || f.type !== 'file') { wU32(out, 0); return E.ISDIR; }
    let total = 0;
    for (let i = 0; i < n; i++) {
      const ptr = rU32(iovs + i * 8);
      const len = rU32(iovs + i * 8 + 4);
      const avail = f.data.length - e.offset;
      const k = Math.max(0, Math.min(len, avail));
      if (k > 0) {
        mem().set(f.data.slice(e.offset, e.offset + k), ptr);
        e.offset += k; total += k;
      }
      if (k < len) break;
    }
    wU32(out, total);
    return 0;
  };

  W.fd_close = (fd) => { fds.delete(fd); return 0; };

  W.fd_seek = (fd, off, whence, out) => {
    const e = fds.get(fd);
    if (!e) return E.BADF;
    const f = FS.get(e.path);
    const size = f && f.data ? f.data.length : 0;
    let base = whence === 1 ? e.offset : (whence === 2 ? size : 0);
    let np = base + Number(off);
    if (np < 0) np = 0;
    e.offset = np;
    wU64(out, np);
    return 0;
  };

  W.fd_tell = (fd, out) => {
    const e = fds.get(fd);
    wU64(out, e ? e.offset : 0);
    return 0;
  };

  W.fd_fdstat_get = (fd, p) => {
    mem().fill(0, p, p + 24);
    if (fd <= 2) mem()[p] = 2;
    else {
      const e = fds.get(fd);
      if (!e) return E.BADF;
      mem()[p] = e.dir ? 3 : 4;
    }
    return 0;
  };

  W.fd_filestat_get = (fd, p) => {
    const e = fds.get(fd);
    mem().fill(0, p, p + 64);
    if (e) {
      const f = FS.get(e.path);
      if (!f) return E.NOENT;
      mem()[p + 24] = f.type === 'dir' ? 3 : 4;
      dv().setBigUint64(p + 32, BigInt(f.data ? f.data.length : 0), true);
    }
    return 0;
  };

  W.fd_readdir = (fd, buf, len, cookie, used) => {
    const e = fds.get(fd);
    if (!e || !e.dir) return E.NOTDIR;
    const pre = e.path === '/' ? '/' : e.path + '/';
    const names = [];
    for (const [k] of FS) {
      if (k === e.path || !k.startsWith(pre)) continue;
      const rest = k.slice(pre.length);
      if (rest && rest.indexOf('/') < 0) names.push(rest);
    }
    names.sort();
    let off = 0;
    const m = mem();
    for (let i = Number(cookie); i < names.length; i++) {
      const b = enc(names[i]);
      const rec = 24 + b.length;
      if (off + rec > len) break;
      const p = buf + off;
      dv().setBigUint64(p, BigInt(i + 1), true);
      dv().setBigUint64(p + 8, BigInt(i + 1), true);
      dv().setUint32(p + 16, b.length, true);
      m[p + 20] = FS.get(pre + names[i]).type === 'dir' ? 3 : 4;
      m.set(b, p + 24);
      off += rec;
    }
    wU32(used, off);
    return 0;
  };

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
let argsArr = ['washm'];
let dbg = { reads: 0, writes: 0, opens: 0, start: 0 };

const fds = new Map();
let nextFd = 4;
const PREOPEN = 3;
const FD_BOOT = 20251219;
let bootJS = '';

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
    for (const a of argsArr) size += enc(a).length + 1;
    wU32(cp, argsArr.length); wU32(sp, size); return 0;
  };
  W.args_get = (vp, bp) => {
    let p = bp;
    for (let i = 0; i < argsArr.length; i++) {
      const b = enc(argsArr[i] + '\0');
      wU32(vp + i * 4, p);
      mem().set(b, p);
      p += b.length;
    }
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
    dbg.writes++;
    if (fd === FD_BOOT) {
      let total = 0;
      for (let i = 0; i < n; i++) {
        const ptr = rU32(iovs + i * 8);
        const len = rU32(iovs + i * 8 + 4);
        if (len) { bootJS += readStr(ptr, len); total += len; }
      }
      wU32(out, total);
      return 0;
    }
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
    dbg.reads++;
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

  W.fd_close = (fd) => {
    if (fd === FD_BOOT) {
      const js = bootJS;
      bootJS = '';
      try {
        if (typeof globalThis.isNode === 'undefined') globalThis.isNode = false;
        if (typeof globalThis.isBrowser === 'undefined') globalThis.isBrowser = true;
        if (typeof globalThis.self === 'undefined') globalThis.self = globalThis;
        (0, eval)(js);
      }
      catch (e) { outBuf.push('bootstrap: ' + (e && e.message ? e.message : String(e))); }
      return 0;
    }
    fds.delete(fd);
    return 0;
  };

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
    const m = mem();
    m.fill(0, p, p + 24);
    if (fd <= 2) {
      m[p] = 2;
    } else {
      const e = fds.get(fd);
      if (!e) return E.BADF;
      m[p] = e.dir ? 3 : 4;
    }
    dv().setBigUint64(p + 8, 0x1FFFFFFFn, true);
    dv().setBigUint64(p + 16, 0x1FFFFFFFn, true);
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
  W.path_open = (dirfd, flags, ptr, plen, oflags, rights, inh, fdflags, out) => {
    dbg.opens++;
    const p = norm(readStr(ptr, plen));
    const create = (oflags & 1) !== 0;
    const trunc = (oflags & 8) !== 0;
    let f = FS.get(p);

    if (f && f.type === 'dir') {
      const fd = openFd(p, true, false);
      wU32(out, fd);
      return 0;
    }
    if (!f) {
      if (!create) return E.NOENT;
      ensureParents(p);
      f = { type: 'file', data: new Uint8Array(0) };
      FS.set(p, f);
    }
    if (trunc) f.data = new Uint8Array(0);
    const append = (fdflags & 1) !== 0;
    const fd = openFd(p, false, append);
    if (append) fds.get(fd).offset = f.data.length;
    wU32(out, fd);
    if (typeof console !== 'undefined') console.log('[open]', p, 'dirfd=' + dirfd, 'oflags=' + oflags, 'fd=' + fd);
    return 0;
  };

  W.path_filestat_get = (dirfd, flags, ptr, plen, out) => {
    const p = norm(readStr(ptr, plen));
    const f = FS.get(p);
    if (!f) return E.NOENT;
    mem().fill(0, out, out + 64);
    mem()[out + 24] = f.type === 'dir' ? 3 : 4;
    dv().setBigUint64(out + 32, BigInt(f.data ? f.data.length : 0), true);
    return 0;
  };

  W.path_create_directory = (dirfd, ptr, plen) => {
    const p = norm(readStr(ptr, plen));
    if (FS.has(p)) return E.EXIST;
    ensureParents(p);
    FS.set(p, { type: 'dir' });
    return 0;
  };

  W.path_remove_directory = (dirfd, ptr, plen) => {
    const p = norm(readStr(ptr, plen));
    const f = FS.get(p);
    if (!f) return E.NOENT;
    if (f.type !== 'dir') return E.NOTDIR;
    for (const [k] of FS) {
      if (k !== p && k.startsWith(p + '/')) return E.NOTEMPTY;
    }
    FS.delete(p);
    return 0;
  };

  W.path_unlink_file = (dirfd, ptr, plen) => {
    const p = norm(readStr(ptr, plen));
    const f = FS.get(p);
    if (!f) return E.NOENT;
    if (f.type === 'dir') return E.ISDIR;
    FS.delete(p);
    return 0;
  };

  W.path_rename = (fd1, p1, l1, fd2, p2, l2) => {
    const a = norm(readStr(p1, l1));
    const b = norm(readStr(p2, l2));
    const f = FS.get(a);
    if (!f) return E.NOENT;
    FS.delete(a);
    ensureParents(b);
    FS.set(b, f);
    return 0;
  };

  W.fd_prestat_get = (fd, p) => {
    if (fd !== PREOPEN) return E.BADF;
    mem()[p] = 0;
    dv().setUint32(p + 4, 1, true);
    return 0;
  };

  W.fd_prestat_dir_name = (fd, p, len) => {
    if (fd !== PREOPEN) return E.BADF;
    mem()[p] = 0x2f;
    return 0;
  };

  W.clock_time_get = (id, prec, out) => {
    dv().setBigUint64(out, BigInt(Date.now()) * 1000000n, true);
    return 0;
  };

  W.random_get = (buf, len) => {
    const m = mem();
    for (let i = 0; i < len; i++) m[buf + i] = Math.floor(Math.random() * 256);
    return 0;
  };

  W.sched_yield = () => 0;
  W.poll_oneoff = (a, b, n, out) => { wU32(out, 0); return 0; };
  W.proc_exit = (code) => { throw { __exit: code }; };

  return { wasi_snapshot_preview1: W };
}

function openFd(path, dir, append) {
  const fd = nextFd++;
  fds.set(fd, { path: norm(path), offset: 0, append: !!append, dir: !!dir });
  return fd;
}

// ---------- wasm 加载 ----------
let compiled = null;

function decodeWasm() {
  const b64 = (typeof window !== 'undefined' && window.__WASM_B64) || '';
  if (!b64) throw new Error('wasm 数据缺失');
  const bin = atob(b64);
  const n = bin.length;
  const bytes = new Uint8Array(n);
  for (let i = 0; i < n; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

async function getModule() {
  if (compiled) return compiled;
  compiled = await WebAssembly.compile(decodeWasm());
  return compiled;
}

// ---------- 执行 ----------
async function run(cmdLine) {
  outBuf = [];
  dbg = { reads: 0, writes: 0, opens: 0, start: 0 };
  argsArr = ['washm', '-c', cmdLine];
  stdinBuf = '';
  stdinPos = 0;

  const mod = await getModule();
  const inst = await WebAssembly.instantiate(mod, buildImports());
  instance = inst;

  fds.clear();
  nextFd = 4;
  fds.set(PREOPEN, { path: '/', offset: 0, dir: true, append: false });

  try {
    if (instance.exports.washm_set_platform) {
      instance.exports.washm_set_platform(1);
    }
    dbg.start++;
    instance.exports._start();
  } catch (e) {
    if (!e || !e.__exit) {
      outBuf.push('error: ' + (e && e.message ? e.message : String(e)));
    }
  }
  return outBuf.join('') || ('[dbg read=' + dbg.reads + ' write=' + dbg.writes + ' open=' + dbg.opens + ' start=' + dbg.start + ']');
}

// ---------- 文件同步 ----------
function exportFS(maxBytes) {
  const limit = maxBytes || 200000;
  const out = {};
  let total = 0;
  for (const [p, f] of FS) {
    if (f.type !== 'file' || !f.data) continue;
    if (total + f.data.length > limit) break;
    out[p] = dec(f.data);
    total += f.data.length;
  }
  return out;
}

function importFS(files) {
  for (const k in files) {
    const p = norm(k);
    ensureParents(p);
    FS.set(p, { type: 'file', data: enc(files[k]) });
  }
}

function listFS() {
  const out = [];
  for (const [p, f] of FS) {
    out.push({ path: p, dir: f.type === 'dir', size: f.data ? f.data.length : 0 });
  }
  return out;
}

// ---------- 暴露 ----------
globalThis.LumoShell = {
  run: run,
  exportFS: exportFS,
  importFS: importFS,
  list: listFS,
  ready: true
};

})();

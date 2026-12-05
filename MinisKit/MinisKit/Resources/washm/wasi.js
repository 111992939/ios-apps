// Lumo 的 WASI 实现：内存文件系统 + 完整调用
// 通过 window.__WASI_IMPL__ 注入给 washm
(function () {
  const E = {
    SUCCESS: 0, BADF: 8, EXIST: 20, INVAL: 28, NOENT: 44,
    NOTDIR: 54, ISDIR: 31, NOSPC: 51, NOTEMPTY: 55, NOTSUP: 58
  };

  const OFLAGS = { CREAT: 1, DIRECTORY: 2, EXCL: 4, TRUNC: 8 };

  // path -> { dir: bool, data: Uint8Array }
  const FS = new Map();
  const fds = new Map();
  let nextFd = 4;
  let outBuf = '';
  let errBuf = '';
  let stdinBuf = new Uint8Array(0);
  let stdinPos = 0;
  let exited = false;
  let currentCmd = 'true';
  let exitCode = 0;

  // instance 由 washm.js 挂在 globalThis.__washm_bootstrap.instance
  function inst() {
    const b = globalThis.__washm_bootstrap;
    if (!b || !b.instance) throw new Error('wasm 未初始化');
    return b.instance;
  }
  function mem() { return new Uint8Array(inst().exports.memory.buffer); }
  function dv() { return new DataView(inst().exports.memory.buffer); }
  function rU32(p) { return dv().getUint32(p, true); }
  function wU32(p, v) { dv().setUint32(p, v, true); }
  function wU64(p, v) { dv().setBigUint64(p, BigInt(v), true); }
  function str(p, n) {
    return new TextDecoder().decode(mem().slice(p, p + n));
  }
  function enc(s) { return new TextEncoder().encode(s); }

  function norm(p) {
    if (!p) return '/';
    if (!p.startsWith('/')) p = '/' + p;
    const parts = [];
    for (const seg of p.split('/')) {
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

  function baseOf(p) {
    if (p === '/') return '/';
    return p.slice(p.lastIndexOf('/') + 1);
  }

  function resolve(dirfd, rel) {
    if (rel.startsWith('/')) return norm(rel);
    let base = '/';
    if (dirfd !== 3) {
      const e = fds.get(dirfd);
      if (e && e.path) base = e.path;
    }
    return norm(base + '/' + rel);
  }

  function fillFilestat(p, path) {
    const m = mem();
    m.fill(0, p, p + 64);
    const e = FS.get(path);
    if (!e) return E.NOENT;
    wU64(p, e.dir ? 3n : 4n);                 // dev
    wU64(p + 8, BigInt(0));                   // ino
    m[p + 16] = e.dir ? 3 : 4;                // filetype
    wU64(p + 24, BigInt(e.dir ? 0 : e.data.length)); // size
    wU64(p + 40, BigInt(Date.now() * 1000000));      // atim
    wU64(p + 48, BigInt(Date.now() * 1000000));      // mtim
    return E.SUCCESS;
  }

  // 预置目录
  ['/', '/dev', '/tmp', '/home', '/root', '/work'].forEach(p => {
    FS.set(p, { dir: true, data: new Uint8Array(0) });
  });
  FS.set('/dev/null', { dir: false, data: new Uint8Array(0) });

  fds.set(0, { stdin: true });
  fds.set(1, { stdout: true });
  fds.set(2, { stderr: true });
  fds.set(3, { path: '/', dir: true });

  const IMPL = {
    // ---------- 输出 ----------
    fd_write(fd, iovs, n, out) {
      let total = 0, s = '';
      for (let i = 0; i < n; i++) {
        const ptr = rU32(iovs + i * 8);
        const len = rU32(iovs + i * 8 + 4);
        if (len) { s += str(ptr, len); total += len; }
      }
      if (fd === 1) outBuf += s;
      else if (fd === 2) errBuf += s;
      else if (fd > 3) {
        const e = fds.get(fd);
        if (!e) return E.BADF;
        if (e.path && FS.has(e.path)) {
          const old = FS.get(e.path).data;
          const add = enc(s);
          const merged = new Uint8Array(old.length + add.length);
          merged.set(old, 0); merged.set(add, old.length);
          FS.set(e.path, { dir: false, data: merged });
        }
      }
      wU32(out, total);
      return E.SUCCESS;
    },

    // ---------- 输入 ----------
    fd_read(fd, iovs, n, out) {
      if (fd !== 0) {
        const e = fds.get(fd);
        if (!e || e.dir) return E.BADF;
        let total = 0;
        const data = FS.get(e.path)?.data || new Uint8Array(0);
        for (let i = 0; i < n; i++) {
          const ptr = rU32(iovs + i * 8);
          const len = rU32(iovs + i * 8 + 4);
          const avail = data.length - e.pos;
          const k = Math.max(0, Math.min(len, avail));
          if (k > 0) {
            mem().set(data.slice(e.pos, e.pos + k), ptr);
            e.pos += k; total += k;
          }
          if (k < len) break;
        }
        wU32(out, total);
        return E.SUCCESS;
      }
      // stdin
      let total = 0;
      const avail = stdinBuf.length - stdinPos;
      for (let i = 0; i < n; i++) {
        const ptr = rU32(iovs + i * 8);
        const len = rU32(iovs + i * 8 + 4);
        const k = Math.max(0, Math.min(len, avail - total));
        if (k > 0) {
          mem().set(stdinBuf.slice(stdinPos + total, stdinPos + total + k), ptr);
          total += k;
        }
        if (k < len) break;
      }
      stdinPos += total;
      wU32(out, total);
      if (total === 0) return 0;  // EOF
      return E.SUCCESS;
    },

    // ---------- 打开 ----------
    path_open(dirfd, oflags, pptr, plen, rights, inh, fdflags, out) {
      const rel = str(pptr, plen);
      const path = resolve(dirfd, rel);
      let e = FS.get(path);

      if (oflags & OFLAGS.DIRECTORY) {
        if (!e) return E.NOENT;
        if (!e.dir) return E.NOTDIR;
        const fd = nextFd++;
        fds.set(fd, { path, dir: true, pos: 0 });
        wU32(out, fd);
        return E.SUCCESS;
      }

      const wantCreate = (oflags & OFLAGS.CREAT) !== 0;
      const wantTrunc = (oflags & OFLAGS.TRUNC) !== 0;

      if (!e) {
        if (!wantCreate) return E.NOENT;
        if (!FS.has(parentOf(path))) return E.NOENT;
        FS.set(path, { dir: false, data: new Uint8Array(0) });
        e = FS.get(path);
      }
      if (e.dir) return E.ISDIR;
      if (wantTrunc) FS.set(path, { dir: false, data: new Uint8Array(0) });

      const fd = nextFd++;
      fds.set(fd, { path, dir: false, pos: 0 });
      wU32(out, fd);
      return E.SUCCESS;
    },

    fd_close(fd) {
      if (fd <= 3) return E.SUCCESS;
      fds.delete(fd);
      return E.SUCCESS;
    },

    fd_seek(fd, offset, whence, out) {
      const e = fds.get(fd);
      if (!e) return E.BADF;
      const size = FS.get(e.path)?.data.length || 0;
      const off = Number(offset);
      if (whence === 0) e.pos = off;
      else if (whence === 1) e.pos += off;
      else e.pos = size + off;
      wU64(out, BigInt(e.pos));
      return E.SUCCESS;
    },

    fd_tell(fd, out) {
      const e = fds.get(fd);
      wU64(out, BigInt(e ? e.pos : 0));
      return E.SUCCESS;
    },

    fd_fdstat_get(fd, p) {
      mem().fill(0, p, p + 24);
      const e = fds.get(fd);
      mem()[p] = (fd <= 2) ? 2 : (e && e.dir ? 3 : 4);
      dv().setBigUint64(p + 8, 0x1FFFFFFFn, true);
      dv().setBigUint64(p + 16, 0x1FFFFFFFn, true);
      return E.SUCCESS;
    },

    fd_filestat_get(fd, p) {
      const e = fds.get(fd);
      if (fd <= 2) {
        mem().fill(0, p, p + 64);
        mem()[p + 16] = 2;
        return E.SUCCESS;
      }
      if (!e) return E.BADF;
      return fillFilestat(p, e.path);
    },

    fd_prestat_get(fd, p) {
      if (fd !== 3) return E.BADF;
      mem().fill(0, p, p + 8);
      mem()[p] = 0;
      wU32(p + 4, 1);
      return E.SUCCESS;
    },

    fd_prestat_dir_name(fd, p, len) {
      if (fd !== 3) return E.BADF;
      mem().set(enc('/').slice(0, len), p);
      return E.SUCCESS;
    },

    // ---------- 目录 ----------
    fd_readdir(fd, buf, bufLen, cookie, used) {
      const e = fds.get(fd);
      if (!e || !e.dir) return E.NOTDIR;
      const prefix = e.path === '/' ? '/' : e.path + '/';
      const names = [];
      for (const k of FS.keys()) {
        if (k === e.path) continue;
        if (!k.startsWith(prefix)) continue;
        const rest = k.slice(prefix.length);
        if (!rest || rest.includes('/')) continue;
        names.push({ name: rest, dir: FS.get(k).dir });
      }
      names.sort((a, b) => a.name < b.name ? -1 : 1);

      let off = 0;
      for (let i = Number(cookie); i < names.length; i++) {
        const n = names[i];
        const nb = enc(n.name);
        const rec = 24 + nb.length;
        const pad = (8 - (rec % 8)) % 8;
        const total = rec + pad;
        if (off + total > bufLen) break;
        const p = buf + off;
        mem().fill(0, p, p + 24);
        wU64(p, BigInt(i + 1));
        wU64(p + 8, BigInt(0));
        wU32(p + 16, nb.length);
        mem()[p + 20] = n.dir ? 3 : 4;
        mem().set(nb, p + 24);
        off += total;
      }
      wU32(used, off);
      return E.SUCCESS;
    },

    path_create_directory(dirfd, pptr, plen) {
      const path = resolve(dirfd, str(pptr, plen));
      if (FS.has(path)) return E.EXIST;
      if (!FS.has(parentOf(path))) return E.NOENT;
      FS.set(path, { dir: true, data: new Uint8Array(0) });
      return E.SUCCESS;
    },

    path_remove_directory(dirfd, pptr, plen) {
      const path = resolve(dirfd, str(pptr, plen));
      const e = FS.get(path);
      if (!e) return E.NOENT;
      if (!e.dir) return E.NOTDIR;
      const prefix = path === '/' ? '/' : path + '/';
      for (const k of FS.keys()) if (k !== path && k.startsWith(prefix)) return E.NOTEMPTY;
      FS.delete(path);
      return E.SUCCESS;
    },

    path_unlink_file(dirfd, pptr, plen) {
      const path = resolve(dirfd, str(pptr, plen));
      const e = FS.get(path);
      if (!e) return E.NOENT;
      if (e.dir) return E.ISDIR;
      FS.delete(path);
      return E.SUCCESS;
    },

    path_rename(fd1, p1, l1, fd2, p2, l2) {
      const a = resolve(fd1, str(p1, l1));
      const b = resolve(fd2, str(p2, l2));
      const e = FS.get(a);
      if (!e) return E.NOENT;
      FS.set(b, e);
      FS.delete(a);
      return E.SUCCESS;
    },

    path_filestat_get(dirfd, flags, pptr, plen, out) {
      const path = resolve(dirfd, str(pptr, plen));
      return fillFilestat(out, path);
    },

    // ---------- 杂项 ----------
    random_get(buf, len) {
      const m = mem();
      for (let i = 0; i < len; i++) m[buf + i] = Math.floor(Math.random() * 256);
      return E.SUCCESS;
    },

    clock_time_get(id, prec, out) {
      const ns = BigInt(Date.now()) * 1000000n;
      wU64(out, ns);
      return E.SUCCESS;
    },

    clock_res_get(id, out) { wU64(out, 1000000n); return E.SUCCESS; },

    args_sizes_get(count, size) {
      const args = ['washm', '-c', currentCmd];
      let total = 0;
      for (const a of args) total += enc(a).length + 1;
      wU32(count, args.length);
      wU32(size, total);
      return E.SUCCESS;
    },

    args_get(argv, buf) {
      const args = ['washm', '-c', currentCmd];
      let off = 0;
      args.forEach((a, i) => {
        wU32(argv + i * 4, buf + off);
        const b = enc(a + '\0');
        mem().set(b, buf + off);
        off += b.length;
      });
      return E.SUCCESS;
    },

    environ_sizes_get(count, size) {
      const env = 'PATH=/usr/local/bin:/usr/bin:/bin\0HOME=/root\0PWD=/root\0TERM=dumb\0';
      wU32(count, 4);
      wU32(size, env.length);
      return E.SUCCESS;
    },

    environ_get(envp, buf) {
      const items = ['PATH=/usr/local/bin:/usr/bin:/bin', 'HOME=/root',
                     'PWD=/root', 'TERM=dumb'];
      let off = 0;
      items.forEach((s, i) => {
        wU32(envp + i * 4, buf + off);
        const b = enc(s + '\0');
        mem().set(b, buf + off);
        off += b.length;
      });
      return E.SUCCESS;
    },

    sched_yield() { return E.SUCCESS; },
    poll_oneoff(a, b, c, d) { wU32(d, 0); return E.SUCCESS; },

    proc_exit(code) { exited = true; exitCode = code; throw new Error('__EXIT__'); }
  };

  window.__WASI_IMPL__ = IMPL;

  // ---------- 给 Swift 用的接口 ----------
  window.LumoShell = {
    ready: false,

    /// 执行一条命令，返回输出（同步跑完整个 _start）
    run(cmd) {
      outBuf = '';
      errBuf = '';
      exited = false;
      currentCmd = cmd;
      stdinBuf = enc('');
      stdinPos = 0;

      try {
        if (typeof window.__washm_start !== 'function') {
          return 'error: shell 未初始化（__washm_start 缺失）';
        }
        window.__washm_start();
      } catch (e) {
        if (!exited) {
          errBuf += 'error: ' + (e && e.message ? e.message : String(e));
        }
      }

      const out = (outBuf + errBuf).replace(/\u001b\[[0-9;]*m/g, '');
      outBuf = '';
      errBuf = '';
      return out.trim();
    },

    /// 写入文件（供 Swift 同步工作区用）
    put(path, text) {
      const p = norm(path);
      FS.set(p, { dir: false, data: enc(text) });
    },

    /// 读取文件
    get(path) {
      const e = FS.get(norm(path));
      return e && !e.dir ? new TextDecoder().decode(e.data) : null;
    },

    list(path) {
      const p = norm(path);
      const prefix = p === '/' ? '/' : p + '/';
      const out = [];
      for (const k of FS.keys()) {
        if (k === p || !k.startsWith(prefix)) continue;
        const rest = k.slice(prefix.length);
        if (rest && !rest.includes('/')) out.push(rest);
      }
      return out.sort();
    },

    /// 预热：触发一次空命令让 shell 初始化
    warmup() { return this.run('true'); }
  };
})();

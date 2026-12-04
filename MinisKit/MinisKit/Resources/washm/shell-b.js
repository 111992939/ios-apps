  W.path_open = (dirfd, flags, ptr, plen, oflags, rights, inh, fdflags, out) => {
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
  stdinBuf = cmdLine + '\nexit\n';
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
    instance.exports._start();
  } catch (e) {
    if (!e || !e.__exit) {
      outBuf.push('error: ' + (e && e.message ? e.message : String(e)));
    }
  }
  return outBuf.join('');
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

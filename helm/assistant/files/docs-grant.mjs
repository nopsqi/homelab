// PreToolUse hook for mcp__docs__convert. The Claude app saves uploads owner-only (0600 in a 0700 folder), and the
// docs sidecar runs as another user (uid 1001, group 1000) on purpose, so it can't open them. Just before a
// conversion, this grants group read on that one file and group access to its folders up to uploads/: the owner
// (claude) can change the mode, the sidecar can't. Only real files under uploads/ after resolving symlinks and `..`,
// with one link (a hardlink in uploads/ can be another name for a file outside it); the vault is already readable
// and anything else is the sidecar's to refuse. Without flags (the RC lines) it decides nothing.
// --by-caps --uploads DIR --root VAULT_ROOT --private-root VAULT_ROOT/Private (the harness runs): it follows the run's switches, from HARNESS_CAPS (the run's
// capabilities that are on, comma-separated), HARNESS_WORKER, HARNESS_ORIGIN (the channel the run's conversation came from)
// and HARNESS_DOCS_ROOTS (the folders the run's switches open, comma-separated, in order; '' for none), all set by the core
// per run (as web-guard.mjs and the write guard read them). The core decides the folders (naila's docsRoots: the vault with
// vault.read, a finance worker's Finance and the own workspace with files.read), so this hook names no worker. It allows
// only a plain file with one link whose real path lies under one of:
//   DIR/<HARNESS_ORIGIN>/, always (Ruling 16: a run converts only its own channel's uploads);  each HARNESS_DOCS_ROOTS entry.
// Each of those counts only when it is no link itself (its real path is where it says). And only with docs.convert on.
// Every other path is denied, and a file under DIR outside DIR/<HARNESS_ORIGIN>/ is denied even when another root holds it:
// the docs sidecar reads every upload through its group, so this deny is the only thing between a run and another channel's
// files. A missing or malformed HARNESS_ORIGIN (not ^[a-z][a-z0-9-]{0,31}$; the scheduler's runs have none, and an image
// older than naila 95dd7a2 sets none) opens no upload at all. It fails closed: a missing or unusable HARNESS_CAPS,
// HARNESS_WORKER or HARNESS_DOCS_ROOTS (an image older than the switches, or than the engine's docs roots, sets none, so its
// runs convert nothing; usable means every entry plain, at --root or under it, none empty, the whole value possibly ''), a
// missing or relative --uploads or --root, a path with `..` or `.` segments, a backslash or a control character, a root that
// is itself a link, or anything unreadable or unexpected is a deny (and the hook command adds `|| exit 2`, so a crash
// blocks too).
// --desk DIR (file actions: the pod's desk, HARNESS_DESK_ROOT, a plain absolute path): an HARNESS_DOCS_ROOTS entry is also
// usable when it lies strictly under DIR (the core gives a run only its own desk folder there, <DIR>/<worker> or
// <DIR>/_test/<worker>, with files.read); without the flag a desk entry is outside --root, so it denies everything, as
// before. A --desk with no value, or a relative or dotted DIR, denies everything.
// --private-root DIR (workers by plan Task 13, required with --by-caps: <VAULT_ROOT>/Private, the private roles' folders): a
// path that is, as given or after resolving symlinks, under DIR/<entry> is denied unless <entry> is the run's own folder,
// HARNESS_PRIVATE_OWN (which the core sets for a private role's run alone) when it is exactly DIR/<HARNESS_WORKER>; compared
// case-insensitively (NFC, lower case), DIR as named and as its real path. So no other role, the lead included, converts a
// file there, whatever root would hold it. A missing, empty, relative or dotted DIR denies everything, uploads included.
// --core-reads URL (security review I1, piece 2b; required with --by-caps): a conversion the checks above allow is asked of the
// core first (askCore below), before any grant, and goes ahead only when the core allows it; anything else is a deny.
// Its own deadline (DEADLINE_MS, downloads Part C fix round, I1): it refuses with exit 2 when it has not decided within 15 s.
// --exclude DIR[,DIR…] (the real phase: /vault/Harness-test) denies every path that is, after resolving symlinks and `..`,
// under one of those dirs, compared case-insensitively (the vault may be a case-insensitive share). It fails closed too: an
// empty or relative entry, or a path that can't be resolved, is a deny.
import { chmodSync, realpathSync, statSync } from 'node:fs'
import { dirname, posix } from 'node:path'

/** The hook's own hard deadline (downloads Part C fix round, I1, as web-guard.mjs's), armed before anything else and well
 *  inside the settings' hook timeout (30 s, onFailure block): Claude Code lets a call through when a hook times out, so
 *  whatever holds this one up (its input never ending, node starting under memory pressure, the core's question) it refuses
 *  the conversion by itself, with exit 2 (a block whatever the output). Not unref'd: each path ends with its own exit. A synchronous
 *  stall (realpathSync on a hung share) holds the timer too: in the harness runs one that ends after the deadline refuses at
 *  the core's question (the first await after it), and one past 30 s is the settings' onFailure block. */
const DEADLINE_MS = 15000
const DEADLINE_TEXT = 'The conversion check took too long, so the conversion is refused.'
setTimeout(() => {
  console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: DEADLINE_TEXT } }))
  console.error(DEADLINE_TEXT)
  process.exit(2)
}, DEADLINE_MS)

const UPLOADS = '/home/claude/.claude/uploads'
/** naila's PRIVATE_REFUSAL (packages/harness/src/floor/paths.ts), word for word. */
const PRIVATE_TEXT = 'That folder is private: only the worker it belongs to may read or write it.'
const fold = (s) => s.normalize('NFC').toLowerCase().normalize('NFC')
const deny = (why) => { console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: why } })); process.exit(0) }
const argOf = (f) => { const i = process.argv.indexOf(f); return i < 0 ? undefined : process.argv[i + 1] }
// an absolute path with no `..` or `.` segment, no backslash, no control character (NUL, newline, …), as the write guard
const plain = (p) => typeof p === 'string' && p.startsWith('/') && !/[\\\x00-\x1f\x7f]/.test(p) && !p.split('/').some((s) => s === '..' || s === '.')

// Security review I1, piece 2b: before a read runs, the hook asks the core (naila Engine.hookRead): POST --core-reads URL (a
// plain http://127.0.0.1:<port>/core-reads: harness-start.sh renders it from CORE_TOOLS_PORT) with the run's own token
// (X-Run-Token: HARNESS_RUN_TOKEN, which the core sets for every run, the researcher's too) and {tool, input, cwd}: the
// input's file_path, path and pattern alone (an Edit's strings could pass the core's 256 KB limit), and Claude Code's cwd. The
// core taints the run's chain and writes its researched marker before it answers, so the taint is in place before the read
// happens. Only 200 with decision allow lets the read run: any other answer, a body that isn't that JSON (the core's
// JSON-RPC errors), no answer within CORE_READS_MS (well inside the hooks' 15 s deadline), a missing or empty token, a hook
// input with no absolute cwd (never guessed) or no usable --core-reads is a refusal. Returns the refusal, or undefined.
const CORE_READS_MS = 10000
async function askCore(e) {
  const at = process.argv.indexOf('--core-reads'), url = at < 0 ? undefined : process.argv[at + 1]
  if (typeof url !== 'string' || !/^http:\/\/127\.0\.0\.1:\d{1,5}\/core-reads$/.test(url)) return 'No core is named for this run (--core-reads), so the read is refused.'
  const token = process.env.HARNESS_RUN_TOKEN
  if (typeof token !== 'string' || token === '') return 'This run has no run token, so the core cannot check the read: it is refused.'
  if (typeof e?.cwd !== 'string' || !e.cwd.startsWith('/')) return 'The hook input names no working folder, so the read is refused.'
  const i = e.tool_input && typeof e.tool_input === 'object' ? e.tool_input : {}
  const input = Object.fromEntries(['file_path', 'path', 'pattern'].filter((k) => Object.hasOwn(i, k)).map((k) => [k, i[k]]))
  try {
    const res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', 'x-run-token': token },
      body: JSON.stringify({ tool: e.tool_name, input, cwd: e.cwd }), signal: AbortSignal.timeout(CORE_READS_MS) })
    const text = await res.text()
    let a
    try { a = JSON.parse(text) } catch { /* not the core's JSON: refused below */ }
    if (res.status === 200 && a?.decision === 'allow') return undefined
    return `The core refused the read (${res.status}${typeof a?.reason === 'string' ? `: ${a.reason}` : ''}).`
  } catch {
    return 'The core did not answer, so the read is refused.'
  }
}

let input = ''
for await (const chunk of process.stdin) input += chunk
const ex = process.argv.indexOf('--exclude')
if (ex >= 0) {
  let ok = false
  try {
    const dirs = (process.argv[ex + 1] ?? '').split(',')
    const p = JSON.parse(input).tool_input?.path
    if (dirs.every((d) => d.startsWith('/')) && typeof p === 'string' && p.startsWith('/')) {
      const real = realpathSync(p).toLowerCase()
      // an excluded dir that doesn't exist still counts by its own name; one that does, by its real path as well
      const roots = dirs.flatMap((d) => { const r = [d.replace(/\/+$/, '')]; try { r.push(realpathSync(d)) } catch {} return r.map((x) => x.toLowerCase()) })
      ok = !roots.some((r) => real === r || real.startsWith(r + '/'))
    }
  } catch { ok = false }
  if (!ok) deny(`Documents in ${process.argv[ex + 1] ?? '(none)'} can't be converted here.`)
}
if (process.argv.includes('--by-caps')) {
  let ok = false, where = 'nowhere', priv = false
  try {
    const caps = process.env.HARNESS_CAPS, w = process.env.HARNESS_WORKER ?? '', o = process.env.HARNESS_ORIGIN, dr = process.env.HARNESS_DOCS_ROOTS
    const origin = typeof o === 'string' && /^[a-z][a-z0-9-]{0,31}$/.test(o) ? o : undefined   // as the core's CHANNEL_NAME
    const upArg = argOf('--uploads'), rootArg = argOf('--root'), withDesk = process.argv.includes('--desk'), deskArg = argOf('--desk')
    // the private root, as named without a trailing / ('' when missing or unusable: everything is denied)
    const prArg = argOf('--private-root'), pr = plain(prArg) ? prArg.replace(/\/+$/, '') : ''
    // exactly what the core writes: on capabilities joined by commas, no spaces, no empty entries (an empty string is none on)
    const usable = typeof caps === 'string' && /^(?:[a-z][a-z-]*\.[a-z][a-z-]*(?:,[a-z][a-z-]*\.[a-z][a-z-]*)*)?$/.test(caps)
    // the core's docs roots: '' is none; else each entry plain and at --root or under it (as named), none empty (the core
    // refuses a root holding a comma, so a comma only ever separates two)
    const v = typeof rootArg === 'string' ? rootArg.replace(/\/+$/, '') : ''   // as named, without a trailing / (no `//` below)
    const inRoot = (e) => plain(e) && (e === (v || '/') || e.startsWith(`${v}/`))
    // --desk: strictly under the desk (never the desk root itself), as named without a trailing /
    const desk = withDesk && plain(deskArg) ? deskArg.replace(/\/+$/, '') : ''
    const inDesk = (e) => desk !== '' && plain(e) && e.startsWith(`${desk}/`) && e.length > desk.length + 1
    const deskOk = !withDesk || desk !== ''
    const given = typeof dr !== 'string' ? undefined : dr === '' ? [] : dr.split(',')
    if (usable && deskOk && pr !== '' && given?.every((e) => inRoot(e) || inDesk(e)) && /^[a-z][a-z0-9-]*$/.test(w) && plain(upArg) && plain(rootArg)) {
      const on = new Set(caps.split(',').filter(Boolean))
      const p = JSON.parse(input).tool_input?.path
      if (on.has('docs.convert') && plain(p)) {
        const up = realpathSync(upArg.replace(/\/+$/, '') || '/')
        // a folder counts only when it is no link itself (its real path is where it says)
        const own = (d) => { try { return realpathSync(d) === d ? [d] : [] } catch { return [] } }
        const mine = origin ? own(posix.join(up, origin)) : []
        const roots = [...mine, ...given.flatMap(own)]
        const u = upArg.replace(/\/+$/, '')   // as named, without a trailing /
        where = [...(origin ? [`${u}/${origin}`] : []), ...given].join(', ') || 'nowhere'
        const real = realpathSync(p)
        // the private folders: the run's own (a private role's, named by the core) and nothing else under DIR
        const ownPriv = process.env.HARNESS_PRIVATE_OWN
        const ownName = plain(ownPriv) && ownPriv.replace(/\/+$/, '') === `${pr}/${w}` ? fold(w) : undefined
        const prs = [pr]; try { prs.push(realpathSync(pr)) } catch { /* no private folder yet: by its name alone */ }
        const othersPrivate = (x) => { const f = fold(x); return prs.map(fold).some((r) => f.startsWith(`${r}/`) && f.slice(r.length + 1).split('/')[0] !== ownName) }
        if ([posix.normalize(p), real].some(othersPrivate)) { priv = true; throw new Error('private') }
        const st = statSync(real)
        const under = (r) => r !== '/' && real.startsWith(r + '/')
        // Ruling 16: another channel's upload is denied, whichever root would hold it
        const foreign = (real === up || under(up)) && !mine.some(under)
        // one link only: a second hard link would make a file outside the roots convertible under a name inside them
        ok = !foreign && roots.some(under) && st.isFile() && st.nlink === 1
      }
    }
  } catch { ok = false }
  if (!ok) deny(priv ? PRIVATE_TEXT : `You may convert only a plain file in ${where} (your capabilities decide which; docs.convert must be on).`)
  // allowed here: the core's turn, before any grant (a deny exits)
  let e
  try { e = JSON.parse(input) } catch { deny('Unreadable tool call.') }
  const why = await askCore(e)
  if (why !== undefined) deny(why)
}
try {
  const p = JSON.parse(input).tool_input?.path
  const real = typeof p === 'string' && p.startsWith('/') ? realpathSync(p) : ''
  const st = real.startsWith(UPLOADS + '/') && statSync(real)
  if (st && st.isFile() && st.nlink === 1) {
    chmodSync(real, st.mode & 0o7777 | 0o040)
    for (let d = dirname(real); d.startsWith(UPLOADS + '/'); d = dirname(d)) chmodSync(d, statSync(d).mode & 0o7777 | 0o050)
  }
} catch { /* nothing granted: the sidecar reports what it can't read */ }
process.exit(0)   // decided (the deadline's timer would hold the process)

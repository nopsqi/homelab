// PreToolUse hook for Read, Glob and Grep. Under ~/.claude only two places may be read: the uploads folder (files the
// user sends from the Claude app land there) and a session's own tool-results (pages WebFetch saved, e.g. PDFs).
// Everything else there, and ~/.claude.json, is refused: the login, the workers' keys, test copies, transcripts.
// Paths are resolved first (.., symlinks), so a link inside uploads can't point back at the login.
// Anywhere else it decides nothing and the normal permission rules apply.
// --by-origin (the harness runs, Ruling 16): of the uploads only uploads/<HARNESS_ORIGIN>/ may be read, the folder of the
// channel the run's conversation came from (the core sets HARNESS_ORIGIN per run). A missing or malformed HARNESS_ORIGIN (not
// ^[a-z][a-z0-9-]{0,31}$: the scheduler's runs, an image older than naila 95dd7a2) opens no upload at all. The run's own
// Read allow is narrowed the same way by the core; this is the defence in depth. Without flags (the RC lines) as before.
// --private-root DIR (workers by plan Task 13; the harness runs, required with --by-origin: <VAULT_ROOT>/Private, the private
// roles' folders): a Read, Glob or Grep whose path, as given or real, lies under DIR/<entry> is denied unless <entry> is the
// run's own folder, HARNESS_PRIVATE_OWN (which the core sets for a private role's run alone) when it is exactly
// DIR/<HARNESS_WORKER>; so every other role, the lead included, is kept out of every entry, one under its own id too. A Glob
// or Grep rooted at DIR, or at any folder above it (the vault root, /), is refused with the core's words: its root is an
// absolute Glob pattern's literal folders (up to its first wildcard segment), else its `path`, else the cwd. Names compare
// case-insensitively (NFC, lower case), DIR as named and as its real path. A missing, empty, relative or dotted DIR denies
// every call.
// --core-reads URL (security review I1, piece 2b; the harness runs, required with --by-origin or --private-root): a call the
// checks below would let through is asked of the core first (askCore below), and runs only when the core allows it.
// Its own deadline (DEADLINE_MS, downloads Part C fix round, I1): it refuses with exit 2 when it has not decided within 15 s.
// Fix round 2 of batch D: with --by-origin (or --private-root) a run reads only its own session's tool-results:
// ~/.claude/projects/<P>/<session_id>/tool-results/, where <P> is the folder of its transcript and both come from Claude
// Code's own hook input (transcript_path ~/.claude/projects/<P>/<session_id>.jsonl, session_id), never from the model. Each
// role runs in its own folder, so <P> is the role's: no run reads another session's saved outputs, another role's (a private
// role's) above all. Hook input without them, or not of that shape, opens no tool-results. Without flags as before.
// --accounts-root DIR (multi-account; the harness runs, required with --by-origin or --private-root: /home/claude/.claude-accounts,
// where each further Claude account keeps its own config dir DIR/<id>, its `projects` a link to ~/.claude/projects, the shared
// session store): every path under DIR, as given or real, is refused, and so is a wildcard before DIR ends; a Glob or Grep
// rooted above DIR is refused too. The one opening: the run's own session's tool-results, when the hook input's transcript_path
// is DIR/<id>/projects/<P>/<session_id>.jsonl: DIR/<id>/projects/<P>/<session_id>/tool-results/ and its real path in the shared
// store, ~/.claude/projects/<P>/<session_id>/tool-results/ (naila's sessionResults in packages/harness/src/floor/paths.ts, copied:
// a path is opened only strictly inside one of the opened folders, as given and as its real path both). A missing, empty,
// relative or dotted DIR denies every call.
import { realpathSync } from 'node:fs'
import { dirname, isAbsolute, resolve } from 'node:path'

/** The hook's own hard deadline (downloads Part C fix round, I1, as web-guard.mjs's), armed before anything else and well
 *  inside the settings' hook timeout (30 s, onFailure block): Claude Code lets a call through when a hook times out, so
 *  whatever holds this one up (its input never ending, node starting under memory pressure, the core's question) it refuses
 *  the read by itself, with exit 2 (a block whatever the output). Not unref'd: each path ends with its own exit. A synchronous
 *  stall (realpathSync on a hung share) holds the timer too: in the harness runs one that ends after the deadline refuses at
 *  the core's question (the first await after it), and one past 30 s is the settings' onFailure block. */
const DEADLINE_MS = 15000
const DEADLINE_TEXT = 'The read check took too long, so the read is refused.'
setTimeout(() => {
  console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: DEADLINE_TEXT } }))
  console.error(DEADLINE_TEXT)
  process.exit(2)
}, DEADLINE_MS)

const CLAUDE = '/home/claude/.claude'
const byOrigin = process.argv.includes('--by-origin')
const o = process.env.HARNESS_ORIGIN
const origin = typeof o === 'string' && /^[a-z][a-z0-9-]{0,31}$/.test(o) ? o : undefined   // as the core's CHANNEL_NAME
const UPLOADS = !byOrigin ? /^\/home\/claude\/\.claude\/uploads(\/|$)/ : origin ? new RegExp(`^/home/claude/\\.claude/uploads/${origin}(/|$)`) : undefined
const why = !byOrigin ? 'Under ~/.claude only uploads/ (files the user sent) and tool-results/ may be read.'
  : origin ? `Under ~/.claude only uploads/${origin}/ (files sent in this conversation's channel) and tool-results/ may be read.`
  : 'Under ~/.claude only tool-results/ may be read: this run came from no channel, so no uploads are open to it.'

// the private folders (--private-root): naila's PRIVATE_SEARCH_REFUSAL and PRIVATE_REFUSAL (packages/harness/src/floor/paths.ts),
// word for word
const PRIVATE_SEARCH = 'search a folder: the vault root holds private folders'
const PRIVATE_TEXT = 'That folder is private: only the worker it belongs to may read or write it.'
// the accounts home (--accounts-root): naila's ACCOUNTS_REFUSAL (packages/harness/src/floor/paths.ts), word for word
const ACCOUNTS_TEXT = "Under ~/.claude-accounts only this session's own tool results may be read."
const plainAbs = (p) => typeof p === 'string' && p.startsWith('/') && !/[\\\x00-\x1f\x7f]/.test(p) && !p.split('/').some((s) => s === '..' || s === '.')
const fold = (s) => s.normalize('NFC').toLowerCase().normalize('NFC')
const prAt = process.argv.indexOf('--private-root'), prArg = prAt < 0 ? undefined : process.argv[prAt + 1]
const accAt = process.argv.indexOf('--accounts-root'), accArg = accAt < 0 ? undefined : process.argv[accAt + 1]
const needPrivate = byOrigin || prAt >= 0 || accAt >= 0
const ACC = needPrivate && plainAbs(accArg) ? accArg.replace(/\/+$/, '') : ''   // '' (none, or `/`): every call is denied
const PR = needPrivate && plainAbs(prArg) ? prArg.replace(/\/+$/, '') : ''   // '' (none, or `/`): every call is denied
const worker = process.env.HARNESS_WORKER, ownEnv = process.env.HARNESS_PRIVATE_OWN
const ownName = PR && typeof worker === 'string' && /^[a-z][a-z0-9-]*$/.test(worker) && plainAbs(ownEnv) && ownEnv.replace(/\/+$/, '') === `${PR}/${worker}` ? fold(worker) : undefined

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

/** The real path of p, or of its nearest existing ancestor (globs and files that don't exist yet). */
const real = (p) => {
  let q = p.split(/[*?[{]/)[0].replace(/\/+$/, '') || '/'
  for (;;) { try { return realpathSync(q) + p.slice(q.length) } catch { if (q === '/') return p; q = dirname(q) } }
}

let input = ''
for await (const chunk of process.stdin) input += chunk
let e = {}
try { e = JSON.parse(input) } catch { /* unreadable: fall through to the deny below */ }
const i = e.tool_input ?? {}
// the run's own session's tool-results (the harness runs; naila's sessionResults, copied): the session id, a project folder
// (Claude Code's slug: no `.`, so never `..`) and an account id of these shapes, from Claude Code's own hook input
const SESSION_ID = /^[A-Za-z0-9-]{1,64}$/
const PROJECT = '[A-Za-z0-9-]{1,255}', ACCOUNT_ID = '[a-z][a-z0-9]{0,15}'
const literal = (x) => x.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
const sessionResults = () => {
  const sid = e.session_id, tr = e.transcript_path
  if (typeof sid !== 'string' || !SESSION_ID.test(sid) || typeof tr !== 'string') return []
  const one = new RegExp(`^${literal(CLAUDE)}/projects/(${PROJECT})/${sid}\\.jsonl$`).exec(tr)
  if (one) return [`${CLAUDE}/projects/${one[1]}/${sid}/tool-results`]
  const extra = ACC ? new RegExp(`^${literal(ACC)}/(${ACCOUNT_ID})/projects/(${PROJECT})/${sid}\\.jsonl$`).exec(tr) : null
  return extra ? [`${ACC}/${extra[1]}/projects/${extra[2]}/${sid}/tool-results`, `${CLAUDE}/projects/${extra[2]}/${sid}/tool-results`] : []
}
// the walled homes, as named and real; a folder's real path counts only where it stays inside them and keeps the session's own
// projects/<P>/<id>/tool-results tail
const ACCS = ACC ? [...new Set([ACC, real(ACC)])] : []
const walls = [...new Set([CLAUDE, real(CLAUDE)]), ...ACCS]
const results = needPrivate ? sessionResults() : []
const opened = [...new Set([...results, ...results.flatMap((r) => {
  const rr = real(r), tail = r.slice(r.lastIndexOf('/projects/'))
  return rr.endsWith(tail) && walls.some((b) => rr.startsWith(`${b}/`)) ? [rr] : []
})])]
const mine = (x) => opened.some((r) => x.startsWith(`${r}/`))
const RESULTS = !needPrivate ? /^\/home\/claude\/\.claude\/projects\/[^/]+\/[^/]+\/tool-results\// : undefined   // the RC lines
const OK = [UPLOADS, RESULTS].filter(Boolean)
const open = (p) => OK.some((r) => r.test(p)) || mine(p)
const home = (p) => p.replace(/^~(?=\/|$)/, '/home/claude')
// Glob's pattern is a path (relative ones start at its `path` or the cwd); Grep's pattern is a regex, not a path.
const globPath = e.tool_name === 'Glob' && typeof i.pattern === 'string' ? resolve(home(i.path ?? e.cwd ?? '/'), home(i.pattern)) : undefined
const raw = [i.file_path, i.path, globPath].filter((p) => typeof p === 'string' && p).map((p) => resolve(e.cwd ?? '/', home(p)))
const paths = raw.map(real)
// A wildcard before ~/.claude ends (/home/claud*/…, /home/*/.claude/…) could match inside it; `..` after one could climb out.
const wild = (p) => { const k = p.search(/[*?[{]/); if (k < 0) return false; const lit = p.slice(0, k)
  // Braces hide paths (uploads/{x,../agents}/*): none under /home/claude, and no `..` anywhere after a wildcard.
  if (p.slice(k).includes('..') || (p.includes('{') && (p.startsWith('/home/claude/') || '/home/claude/'.startsWith(lit)))) return true
  return CLAUDE.startsWith(lit) || ((lit + '/').startsWith(CLAUDE + '/') && !open(lit)) }
const inside = (p) => p === '/home/claude/.claude.json' || ((p === CLAUDE || p.startsWith(CLAUDE + '/')) && !open(p))
// --accounts-root: a path under DIR (as named or real) that is not strictly inside the run's own session's tool-results, or a
// wildcard before DIR ends (/home/claude/.claude-acc*/…, /home/*/.claude-accounts/…)
const under = (x, b) => x === b || x.startsWith(`${b}/`)
const walled = (p) => ACCS.some((a) => under(p, a)) && !mine(p)
const wildAcc = (p) => { const k = p.search(/[*?[{]/); return k >= 0 && ACCS.some((a) => a.startsWith(p.slice(0, k))) }
// A Glob or Grep rooted above ~/.claude or the accounts home (/home/claude, /home, /) would search inside it.
const above = (p) => e.tool_name !== 'Read' && (p === '/' || [CLAUDE, ...ACCS].some((h) => h.startsWith(p.replace(/\/\*\*.*$/, '').replace(/\/+$/, '') + '/')))
// the private roots (as named and real, folded); a path under an entry of one but the run's own folder
const prs = PR ? [...new Set([PR, real(PR)])].map(fold) : []
const othersPrivate = (p) => { const f = fold(p); return prs.some((r) => f.startsWith(`${r}/`) && f.slice(r.length + 1).split('/')[0] !== ownName) }
// a Glob or Grep's root: an absolute pattern's literal folders, else its path, else the cwd; it may not be DIR or above it
const searchRoot = () => {
  const pat = e.tool_name === 'Glob' && typeof i.pattern === 'string' ? home(i.pattern) : undefined
  if (pat !== undefined && pat.startsWith('/')) { const segs = pat.split('/').slice(1), k = segs.findIndex((x) => /[*?]/.test(x)); return resolve(`/${(k < 0 ? segs : segs.slice(0, k)).join('/')}`) }
  return resolve(e.cwd ?? '/', home(typeof i.path === 'string' && i.path !== '' ? i.path : (e.cwd ?? '/')))
}
const atOrAbove = (x) => { const f = fold(x); return prs.some((r) => f === r || f === '/' || r.startsWith(`${f}/`)) }
let denied = false
const deny = (why) => { denied = true; console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: why } })) }
// Patterns get the plain wildcards only (*, ?, **: none of them climbs past a `/`). Braces can hold absolute or `..`
// alternatives, classes and escapes can spell `..` without the text: all refused, on the raw pattern, wherever the
// search starts. Covers Glob's pattern and Grep's file filter.
const pats = [e.tool_name === 'Glob' ? i.pattern : undefined, e.tool_name === 'Grep' ? i.glob : undefined].filter((p) => typeof p === 'string')
const sneaky = pats.some((p) => /[{}[\]\\]/.test(p) || p.includes('..'))
if (needPrivate && !PR) deny('No private root is set for this run, so nothing may be read.')
else if (needPrivate && !ACC) deny('No accounts root is set for this run, so nothing may be read.')
else if (sneaky) deny('Use plain wildcards only (*, ?, **) in file patterns: no {braces}, [classes], backslashes or `..`. Search twice instead of using braces.')
else if (e.tool_name && ([...raw, ...paths].some(walled) || raw.some(wildAcc))) deny(ACCOUNTS_TEXT)
else if (!e.tool_name || paths.some(inside) || raw.some(wild)) deny(why)
else if (paths.some(above)) deny('That search would include ~/.claude: search a narrower folder (the vault, an upload folder, your own folder).')
else if (PR && e.tool_name !== 'Read' && (() => { const r = searchRoot(); return [r, real(r)].some(atOrAbove) })()) deny(PRIVATE_SEARCH)
else if (PR && [...raw, ...paths].some(othersPrivate)) deny(PRIVATE_TEXT)
// the harness runs: what the checks above let through runs only when the core allows it (a deny stays a deny)
if (!denied && needPrivate) { const why = await askCore(e); if (why !== undefined) deny(why) }
process.exit(0)   // decided (the deadline's timer would hold the process)

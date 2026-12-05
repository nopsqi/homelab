// PreToolUse hook for the harness runs' writes: Write and Edit (files.write), MultiEdit and NotebookEdit (always refused), and
// the vault and finance-notes servers' write tools (mcp__vault__write_inbox, mcp__vault__append_daily,
// mcp__vault__workers_write, mcp__finance-notes__*).
// Researched runs first: once a researcher report came back in a run's chain, the core puts an empty file named
// `researched` (naila's WEB_RESEARCHED_MARKER) in the run's own web slots folder HARNESS_WEB_SLOTS, and from then on every
// one of these tools is refused (web text may have shaped the call). The core sets HARNESS_WEB_SLOTS beside HARNESS_WORKER
// and HARNESS_CAPS for every tools run, and this hook serves only those (it is in the harness settings alone), so a run with
// no HARNESS_WORKER, or with one but no HARNESS_WEB_SLOTS naming a folder, is refused too (fail closed). With no marker,
// the servers' tools are left to the run's settings (no decision here).
// Write and Edit may then write only inside the run's own workspace (or a private role's own folder, below),
// <root>/<worker>/, where root (<VAULT_ROOT>/Naila/Workspace) comes from --root on the hook's command line, rendered by
// harness-start.sh, never from the run's env (P18), and the worker from HARNESS_WORKER, which the core sets per run.
// The path is resolved first: no `..`, the real path of its nearest existing ancestor (so a link can't lead out), the
// workspace itself may not be a link, and an existing target must be a plain file with one link (a hardlink could be
// another name for a file outside). Anything else, a missing --root or worker included, is a deny; the hook command adds
// `|| exit 2`, so a crash blocks too. Inside the workspace it decides nothing: the run's settings still have to allow the
// write (files.write on), so this guard alone never opens a write.
// --private-root DIR (workers by plan Task 13, required: <VAULT_ROOT>/Private, the private roles' folders): a private role's
// workspace is its own folder there, so Write and Edit write inside DIR/<worker>/ (and not <root>/<worker>/) when the run names it as its own
// (HARNESS_PRIVATE_OWN, which the core sets for a private role's run alone, exactly DIR/<HARNESS_WORKER>); a path that is, as
// given or real, under any other entry of DIR is refused with the core's words (case-insensitively, NFC, lower case), whoever
// writes, the lead included. The run's settings still decide inside it (call 11). A missing, empty, relative or dotted DIR
// refuses every call.
// --core-reads URL (security review I1, piece 2b; required for Edit): an Edit reads the file it changes (its answer quotes it),
// so one the checks above let through is asked of the core first (askCore below, as the read guard asks), and goes ahead only
// when the core allows it. MultiEdit is refused before that; Write and the servers' tools read nothing and never ask.
// Claude Code lets a call through when a hook times out (unless the settings say onFailure "block", which harness-start.sh
// sets), so this hook also stops itself: if it has not decided within DEADLINE_MS (its input, the core's question on an Edit,
// anything else) it refuses with exit 2.
import { lstatSync, realpathSync, statSync } from 'node:fs'
import { posix } from 'node:path'

/** naila's WEB_RESEARCHED_MARKER (packages/harness/src/floor/web-rules.ts). */
const RESEARCHED_MARKER = 'researched'
/** naila's RESEARCHED_WRITE_REFUSED (packages/harness/src/research.ts), word for word (tests/floor-conformance.sh). */
const RESEARCHED_TEXT = "A web search happened in this message, so files can't be written in it: ask again in a message of its own."
/** naila's PRIVATE_REFUSAL (packages/harness/src/floor/paths.ts), word for word. */
const PRIVATE_TEXT = 'That folder is private: only the worker it belongs to may read or write it.'
const fold = (s) => s.normalize('NFC').toLowerCase().normalize('NFC')
/** The tools the marker stops. */
const MARKED = new Set(['Write', 'Edit', 'MultiEdit', 'NotebookEdit', 'mcp__vault__write_inbox', 'mcp__vault__append_daily', 'mcp__vault__workers_write'])
const marked = (t) => typeof t === 'string' && (MARKED.has(t) || t.startsWith('mcp__finance-notes__'))

const deny = (why) => {
  console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: why } }))
  process.exit(0)
}
/** The hook's own hard deadline, well inside the settings' hook timeout (30 s), armed before the input is read and kept
 *  through the core's question (downloads Part C fix round, I1). Not unref'd (as web-guard.mjs's): each path ends with its own
 *  exit, so it never keeps a decided hook alive. */
const DEADLINE_MS = 15000
const DEADLINE_TEXT = 'The write check took too long, so the write is refused.'
setTimeout(() => {
  console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: DEADLINE_TEXT } }))
  console.error(DEADLINE_TEXT)
  process.exit(2)
}, DEADLINE_MS)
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
// no `..` or `.` segment, no backslash, no control character (NUL, newline, …)
const plain = (p) => typeof p === 'string' && p.startsWith('/') && !/[\\\x00-\x1f]/.test(p) && !p.split('/').some((s) => s === '..' || s === '.')
try {
  const at = process.argv.indexOf('--root')
  const rootArg = at < 0 ? undefined : process.argv[at + 1]
  if (!plain(rootArg) || !/^\/[A-Za-z0-9._ /-]+$/.test(rootArg)) deny('No workspace root is set for this run, so nothing may be written.')
  const pat = process.argv.indexOf('--private-root')
  const prArg = pat < 0 ? undefined : process.argv[pat + 1]
  const pr = plain(prArg) && /^\/[A-Za-z0-9._ /-]+$/.test(prArg) ? prArg.replace(/\/+$/, '') : ''
  if (!pr) deny('No private root is set for this run, so nothing may be written.')
  const w = process.env.HARNESS_WORKER ?? ''
  if (!/^[a-z][a-z0-9-]*$/.test(w)) deny('This run has no worker, so it has no workspace to write in.')
  // the run's own private folder: a private role's, named by the core
  const ownEnv = process.env.HARNESS_PRIVATE_OWN
  const ownPrivate = plain(ownEnv) && ownEnv.replace(/\/+$/, '') === `${pr}/${w}`
  let e = {}
  try { e = JSON.parse(input) } catch { deny('Unreadable tool call.') }
  const t = e?.tool_name
  if (!marked(t)) deny('Not a write tool.')
  const slots = process.env.HARNESS_WEB_SLOTS
  if (!plain(slots)) deny("This run has no web slots folder (HARNESS_WEB_SLOTS), so nothing may be written.")
  if (!statSync(slots).isDirectory()) deny("This run's web slots folder is missing, so nothing may be written.")
  const researched = () => { try { lstatSync(posix.join(slots, RESEARCHED_MARKER)); deny(RESEARCHED_TEXT) } catch (x) { if (x?.code !== 'ENOENT') throw x } }
  researched()
  if (t.startsWith('mcp__')) process.exit(0)   // a server's write tool, no marker: the run's settings decide
  if (t !== 'Write' && t !== 'Edit') deny('Not a write tool.')
  const p = e.tool_input?.file_path
  const where = ownPrivate ? `${pr}/${w}/` : `${rootArg.replace(/\/+$/, '')}/${w}/`
  if (!plain(p)) deny(`Write only with a plain absolute path (no ..) inside your workspace ${where}`)
  const root = realpathSync(rootArg.replace(/\/+$/, '') || '/')
  const realOr = (x) => { try { return realpathSync(x) } catch { return undefined } }
  const realPr = realOr(pr)
  // the workspaces: <root>/<worker>, and a private role's own folder; each that exists may not be a link, and one must exist
  const wss = []
  // a private role's workspace is its own folder alone, never <root>/<worker> (fix round 1 of batch D, minor 1: the port's ownWs)
  for (const x of ownPrivate ? (realPr === undefined ? [] : [posix.join(realPr, w)]) : [posix.join(root, w)]) {
    const r = realOr(x)
    if (r === undefined) continue
    if (r !== x) deny(`Your workspace ${where} is a link; nothing may be written there.`)
    wss.push(x)
  }
  if (!wss.length) throw new Error('no workspace')
  // the nearest existing ancestor's real path, plus the part that doesn't exist yet
  let q = posix.normalize(p).replace(/\/+$/, '') || '/', rest = ''
  for (;;) {
    try { lstatSync(q); break } catch {
      if (q === '/') deny('Unresolvable path.')
      rest = `/${posix.basename(q)}${rest}`
      q = posix.dirname(q)
    }
  }
  const real = realpathSync(q) + rest
  // another role's private folder (or, for a role that is not private, any entry there), as given or real
  const prs = [...new Set([pr, ...(realPr === undefined ? [] : [realPr])])].map(fold)
  const others = (x) => { const f = fold(x); return prs.some((r) => f.startsWith(`${r}/`) && (!ownPrivate || f.slice(r.length + 1).split('/')[0] !== fold(w))) }
  if ([posix.normalize(p), real].some(others)) deny(PRIVATE_TEXT)
  if (!wss.some((x) => real.startsWith(`${x}/`))) deny(`You may write only inside your workspace ${where}`)
  if (!rest) {
    const st = statSync(real)
    if (!st.isFile() || st.nlink !== 1) deny('Only a plain file (one link) in your workspace may be overwritten.')
  }
  // the reads among these tools (naila HOOK_READS: Edit, MultiEdit) run only when the core allows them
  // review M3: an Edit's own read may be the one that taints (the core writes the marker before it allows), so the marker
  // is looked at again after the core's allow
  if (t === 'Edit' || t === 'MultiEdit') { const why = await askCore(e); if (why !== undefined) deny(why); researched() }
} catch {
  deny('The write could not be checked, so it is refused.')
}
// inside the workspace: no decision, the run's settings decide
process.exit(0)

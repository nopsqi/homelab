#!/usr/bin/env bash
# Usage: tests/floor-conformance.sh <naila-dir>
# The chart side of naila's floor conformance suite (spec §5.3.6). naila's packages/harness/test/floor/cases.json holds the
# permission cases; its floor-conformance.test.ts decides each one with the core's ports of the chart hooks (decidePath,
# decideWeb, grantDocs). This script runs every case tagged hook:<name> through that hook in helm/assistant/files/, so a
# port and its hook can't drift apart:
#  - it builds the cases' `tree` in a temp folder T, and runs the hook as harness-start.sh (or claude.yaml) renders it:
#    read-guard.mjs --by-origin --private-root <phase root>/Private; harness-write-guard.mjs --root <phase root>/<workspace
#    root> (the profile's, Naila/Workspace in production: vault-mcp's layout of the rendered prod profile) --private-root
#    <phase root>/Private; docs-grant.mjs --by-caps --uploads <uploads> --root <phase root> --private-root <phase root>/Private
#    [--exclude <phase root>/<VAULT_EXCLUDE dir>,…] (real phase); web-guard.mjs
#    --by-worker. The rendered /vault and /home/claude/.claude/uploads don't exist here, so --root and --uploads name T's
#    (F14); a path under ~/.claude stays the literal /home/claude/.claude;
#  - it pipes the Claude Code hook input {tool_name, tool_input, cwd} (cwd: T/work/<role>, also the hook's own) into the hook, with
#    the env the core gives the run: naila's hookEnv (packages/harness/dist/floor/hook-env.js, its roster installed from the
#    cases' own role fixtures, cases.json `roles`: a roles spec v5 with the roles chief, ledger, planner, watch and scout; and,
#    since pure-core phase 4, the setup the chart renders for production installed from the prod render's
#    harness-setup.json (helm template, values.yaml + values.prod.yaml: naila's parseSetup with the job requests beside it,
#    then installSetup; the core's policy reads the profile's paths); build naila first) for the case's role (run.role), switches, origin and asked flag in the case's tree and phase (HARNESS_CAPS,
#    HARNESS_WORKER, HARNESS_ORIGIN when the run has one,
#    HARNESS_DOCS_ROOTS), plus HARNESS_WEB_SLOTS (a fresh, empty slots folder per case). Its HARNESS_CAPS must equal this
#    script's own (the case's capabilities in naila's CAPABILITY_IDS order, comma-joined; an asked run's without naila's
#    ASKED_RUN_CAPS), else the case fails as a drift. It checks that the hook prints a deny exactly when the case says so: `hook` where a ruling
#    makes the core stricter than the hook (named in `ruling`), else `expect` (a case's `expectBy`, run.extraRead and
#    run.extraWrite concern the naila runners' policies only: no hook reads them). A hook that exits non-zero fails the case
#    (it would block, but no case expects a crash);
#  - hook:web-guard cases run as `node --import <tmp>/dns-stub.mjs web-guard.mjs --by-worker`: the stub (written below, never
#    part of the chart) replaces dns.promises.lookup with the case's `web.dns` (env STUB_DNS; an unlisted name fails), logs
#    every name looked up (env STUB_DNS_LOG) and makes the callback dns.lookup fail, so no case touches the network; the
#    slots folder holds the case's `web.used` slots. Each web case must also give the refusal text WEB_TEXT[reason] word for
#    word (WEB_TEXT imported from naila's block), look up exactly the names in `web.lookups` (as sets), and take one slot of
#    its kind when allowed, none when refused. The allow cases name .example hosts, which never resolve: a stub that didn't
#    take effect fails them;
#  - homelab-only checks: the web guard without --by-worker, without or with an empty HARNESS_CAPS, with a web switch beside
#    another one, with web switches named only in the tool input, with one web switch alone, and with HARNESS_WORKER naming
#    the lead beside web switches (it decides by the run's switches alone, never by the role's name), a missing slots folder, the researched marker
#    is no slot, a resolver that never answers (refused after the 5 s race), and the hook's own 15 s deadline (stdin never
#    closes: a deny with exit 2, since Claude Code lets a call through when a hook times out); the write guard refuses every
#    write tool (and the vault and finance-notes servers' write tools) in a run marked researched or with no slots folder, and
#    has the same 15 s deadline on its input; its refusal text is naila's RESEARCHED_WRITE_REFUSED, read from naila's built
#    dist (packages/harness/dist/research.js: build naila first), word for word;
#  - file actions Task 17: every docs-grant case runs again with --desk (production's hook carries HARNESS_DESK_ROOT) and
#    gives the same verdict; naila's cases-desk.json (beside cases.json) runs through docs-grant.mjs --desk <T's desk> in
#    cases.json's tree plus its own desk part, with the core's env for a policy context holding deskRoot, each case agreeing
#    with its expectation and with the core's port (grantDocs on the same policy, from the built dist);
#  - workers by plan Task 13: naila's cases-private.json (Task 11: the private folders; its own role fixtures, keeper a
#    private role) runs every hook case through its hook with --private-root, in cases.json's tree plus its own part, with
#    the core's env (hookEnv: HARNESS_PRIVATE_OWN for the private role's run alone), each agreeing with its expectation and
#    with the core's port (floor-model.ts port(), from the built dist), and giving the port's private text word for word;
#    private files, Part 3: its tree's desk ($D, the policy context's deskRoot, docs-grant.mjs --desk) holds keeper's and
#    chief's job folders: the docs grant opens a private role's desk to it alone, and it reaches no other role's desk;
#  - multi-account Task 8: the read guard runs with --accounts-root /home/claude/.claude-accounts right after --by-origin (as
#    harness-start.sh renders it). naila's cases-accounts.json (Task 7: every further Claude account's dir) runs every hook
#    case through its hook in cases.json's tree, A16's with its transcript as Claude Code's hook input names the session, each
#    agreeing with its expectation and with the core's port (decidePath given the session, grantDocs), a walled read giving the
#    port's ACCOUNTS_REFUSAL word for word. Homelab-only, in a temp home standing in for /home/claude (an account's `projects`
#    a link to ~/.claude/projects, the shared store): a run on account `second` reads its own session's tool-results by the
#    account's path and by the store's, asking the core once each, and nothing else under the accounts home (another
#    account's path to the same file, another session's, the login, a `..` climb, a link out, the folder itself, a wildcard
#    before the accounts home ends, a search above it); and with no, an empty, a relative or a dotted --accounts-root every call
#    is denied, an ordinary vault read included. Account switch Task 7: naila Task 4's accounts settings file cases (A21 to A24,
#    A27) are hook cases too; homelab-only, the read guard as rendered refuses the file's temp copy (accounts.json.tmp-9-1), its
#    moved-aside copy (accounts.json.bad-1) and a grep of the accounts home for `active`; and the static settings
#    (harness-settings.json) deny Read, Edit and Write of //home/claude/.claude-accounts/accounts.json, each right after its
#    tool's accounts transcripts line, and hold every entry of naila's built FLOOR_DENY. Brain pool Task 15: the same for the
#    login page's brain choices, brains.json, and the core's view of them, brains-view.json: their hook cases (A33 to A36, A39,
#    A45 to A48, A51), homelab-only each file, its temp and its moved-aside copy and a grep of the accounts home for
#    `changedAt`, and their Read, Edit and Write denies right after the accounts.json one, brains.json first;
#  - security review I1, piece 2b: the read, write and docs hooks run with --core-reads <a stub core> right after
#    --private-root (the stub, core-stub.mjs below, answers by the run token it is sent; every case runs with one it allows),
#    and each case that a hook lets through must have asked it exactly once, POST /core-reads as JSON with no bearer, body
#    {tool, input: file_path, path and pattern alone, cwd}; one it denies, none. Homelab-only checks then run an allowed Read,
#    Glob, Grep, convert and Edit against every refusal: no, or an empty, run token; no or a relative cwd; no usable
#    --core-reads; each non-allow answer (400, 401, 500, 413, a JSON-RPC error body with 200, a refuse with 200, 201, text);
#    no core listening; and a core that never answers (refused at about 10 s, inside the 15 s deadline). MultiEdit is refused
#    before any question, and the RC lines' hooks (no flags) never ask;
#  - downloads Part C fix round, I1: the read guard, the docs grant and the write guard (Edit and MultiEdit) each refuse by
#    themselves at their own 15 s deadline (DEADLINE_MS, armed before the input is read, never unref'd), exit 2, a deny and
#    "took too long": with an input that never ends; with an input that ends at 6 s and a core that never answers (the deadline
#    outlives the question); and after a first realpathSync stalled for 17 s (a hung share: a stall that ends late never lets
#    the read through);
#  - it checks that harness-start.sh and claude.yaml still render those hook commands (the web, write, read and docs hooks with
#    their 30 s timeout and onFailure block), and that web-guard.mjs carries naila's
#    web-rules block byte for byte (the text between the web-rules:begin and web-rules:end lines, each once in both files, read
#    from the source packages/harness/src/floor/web-rules.ts, so no build of naila is needed and a stale dist can't hide a drift).
# Node (and helm with python3's yaml to render the prod setup) only: no containers, no network but the stub core on 127.0.0.1. The two hang cases and the deadline checks wait for real (about 5 s, 5 s and 15 s,
# the two deadlines at once; the core that never answers, about 10 s, all hooks at once; the read hooks' deadlines, about
# 15 to 17 s, all at once).
set -euo pipefail
naila="${1:?usage: tests/floor-conformance.sh <naila-dir>}"
repo="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
cases="$naila/packages/harness/test/floor/cases.json"
[ -f "$cases" ] || { echo "FAIL: no cases at $cases"; exit 2; }
priv="$(mktemp -d)"
trap 'rm -rf "$priv"' EXIT
export TMPDIR="$priv"
# the prod render's setup file and the job requests beside it (ConfigMap assistant-harness), as the harness pod mounts them
mkdir -p "$priv/config"
helm template "$repo/helm/assistant" -f "$repo/helm/assistant/values.yaml" -f "$repo/helm/assistant/values.prod.yaml" | python3 -c '
import sys, os, yaml
docs = [d for d in yaml.safe_load_all(sys.stdin) if d]
cm = [d for d in docs if d["kind"] == "ConfigMap" and d["metadata"]["name"] == "assistant-harness"]
data = cm[0]["data"] if len(cm) == 1 else {}
# the channels the core reads (HARNESS_CHANNELS): it installs the test channels from them (a test-origin run has the _test desk)
dep = [d for d in docs if d["kind"] == "Deployment" and d["metadata"]["name"] == "assistant-harness"]
chans = [e.get("value") for c in (dep[0]["spec"]["template"]["spec"]["containers"] if dep else []) if c["name"] == "harness" for e in c.get("env", []) if e["name"] == "HARNESS_CHANNELS"]
if len(chans) != 1: sys.exit("FAIL: the prod render has no HARNESS_CHANNELS on the harness container")
open(os.path.join(sys.argv[1], "harness-channels.json"), "w").write(chans[0])
if "harness-setup.json" not in data: sys.exit("FAIL: the prod render has no harness-setup.json in ConfigMap assistant-harness")
for k, v in data.items():
    if k == "harness-setup.json" or k.startswith("harness-job-"): open(os.path.join(sys.argv[1], k), "w").write(v)
' "$priv/config" || exit 1
cat > "$priv/dns-stub.mjs" <<'EOF'
// Test only (tests/floor-conformance.sh): loaded with node --import before web-guard.mjs, never part of the chart.
import dns from 'node:dns'
import { appendFileSync } from 'node:fs'
import { syncBuiltinESMExports } from 'node:module'
import { isIP } from 'node:net'
const table = JSON.parse(process.env.STUB_DNS ?? '{}')
const fail = (code) => Object.assign(new Error(`stub lookup: ${code}`), { code })
dns.promises.lookup = async (name) => {
  if (process.env.STUB_DNS_LOG) appendFileSync(process.env.STUB_DNS_LOG, `${name}\n`)
  const a = Object.hasOwn(table, name) ? table[name] : 'fail'
  if (a === 'hang') return new Promise(() => {})
  if (a === 'nxdomain') throw fail('ENOTFOUND')
  if (!Array.isArray(a)) throw fail('ESERVFAIL')
  return a.map((address) => ({ address, family: isIP(address) || 4 }))
}
// nothing else reaches a real resolver
dns.lookup = (...args) => { const cb = args.at(-1); process.nextTick(() => cb(fail('ESTUB'))) }
syncBuiltinESMExports()
EOF
cat > "$priv/core-stub.mjs" <<'EOF'
// Test only (tests/floor-conformance.sh): the core's POST /core-reads as the read hooks see it (naila Engine.hookRead, security
// review I1 piece 2), never part of the chart. Its answer is keyed by the X-Run-Token the hook sends (its kind: the part
// before the first colon); every request is logged (STUB_CORE_LOG, one JSON line, written before the answer) so the checks
// see what each hook asked.
import { appendFileSync, writeFileSync } from 'node:fs'
import { createServer } from 'node:http'
import { join } from 'node:path'
const RPC = JSON.stringify({ jsonrpc: '2.0', error: { code: -32603, message: 'internal error' }, id: null })
const answers = {
  allow: [200, JSON.stringify({ decision: 'allow', researched: false })],
  'refuse-400': [400, JSON.stringify({ decision: 'refuse', reason: 'the tool input is not an object' })],
  'refuse-401': [401, JSON.stringify({ decision: 'refuse', reason: 'the run token names no live run' })],
  'refuse-500': [500, JSON.stringify({ decision: 'refuse', reason: "the run's researched marker could not be written" })],
  'rpc-500': [500, RPC], 'rpc-413': [413, RPC], 'rpc-200': [200, RPC],
  'refuse-200': [200, JSON.stringify({ decision: 'refuse', reason: 'no' })],
  'allow-201': [201, JSON.stringify({ decision: 'allow', researched: false })],
  'allow-text': [200, 'allow'],
}
// review M3: `taint:<slots folder>` reads web text: the core writes the run's researched marker there, then allows
const taints = (token) => /^taint:\//.test(token) ? token.slice('taint:'.length) : undefined
const server = createServer((req, res) => {
  let body = ''
  req.on('data', (x) => { body += x })
  req.on('end', () => {
    const token = req.headers['x-run-token']
    appendFileSync(process.env.STUB_CORE_LOG, `${JSON.stringify({ token, method: req.method, url: req.url, type: req.headers['content-type'], auth: req.headers.authorization, body })}\n`)
    const kind = typeof token === 'string' ? token.replace(/:.*$/s, '') : ''
    if (kind === 'hang') return   // never answers
    const slots = taints(token)
    if (slots !== undefined) {
      writeFileSync(join(slots, 'researched'), '')
      return res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify({ decision: 'allow', researched: true }))
    }
    const [status, text] = answers[kind] ?? [401, JSON.stringify({ decision: 'refuse', reason: 'unknown token' })]
    res.writeHead(status, { 'content-type': 'application/json' }).end(text)
  })
})
server.listen(0, '127.0.0.1', () => console.log(server.address().port))
EOF
cat > "$priv/run.mjs" <<'EOF'
import { spawn, spawnSync } from 'node:child_process'
import { createServer } from 'node:http'
import { existsSync, linkSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, symlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join, posix } from 'node:path'

const [repo, naila, casesFile, stub, configDir, coreStub] = process.argv.slice(2)
const FILES = join(repo, 'helm/assistant/files')
const { tree, roles, cases } = JSON.parse(readFileSync(casesFile, 'utf8'))
let fail = 0
const bad = (m) => { console.log(`FAIL: ${m}`); fail = 1 }

// The web rules: the text between the markers, each marker line exactly once, in web-guard.mjs and naila's web-rules.ts
const BEGIN = '// web-rules:begin\n', END = '// web-rules:end\n'
const blockOf = (file) => {
  const src = readFileSync(file, 'utf8')
  const count = (m) => src.split('\n').filter((l) => `${l}\n` === m).length
  if (count(BEGIN) !== 1 || count(END) !== 1) return undefined
  const i = src.indexOf(BEGIN), j = src.indexOf(END)
  return j > i ? src.slice(i + BEGIN.length, j) : undefined
}
const rulesTs = join(naila, 'packages/harness/src/floor/web-rules.ts')
const ours = blockOf(join(FILES, 'web-guard.mjs')), theirs = blockOf(rulesTs)
if (ours === undefined || theirs === undefined) bad('web-guard.mjs or naila web-rules.ts lacks the web-rules markers, each exactly once')
else if (ours !== theirs) bad('web-rules block != naila\'s: web-guard.mjs must carry packages/harness/src/floor/web-rules.ts\'s block byte for byte')
else console.log(`OK: web-rules block == naila's (${theirs.split('\n').length - 1} lines, byte for byte)`)
// WEB_TEXT and the marker name from naila's block (its one import first)
const blockFile = join(mkdtempSync(join(tmpdir(), 'rules-')), 'web-rules.mjs')
writeFileSync(blockFile, `import { isIP } from 'node:net'\n${theirs ?? ''}`)
const { WEB_TEXT, WEB_RESEARCHED_MARKER } = await import(blockFile)
if (!WEB_TEXT || WEB_RESEARCHED_MARKER !== 'researched') bad(`naila's block has no WEB_TEXT or its marker is ${WEB_RESEARCHED_MARKER}`)
const wgSrc = readFileSync(join(FILES, 'harness-write-guard.mjs'), 'utf8')
if (!wgSrc.includes(`const RESEARCHED_MARKER = '${WEB_RESEARCHED_MARKER}'`)) bad(`harness-write-guard.mjs's RESEARCHED_MARKER is not naila's WEB_RESEARCHED_MARKER (${WEB_RESEARCHED_MARKER})`)
// the core's own env for a run (pure core Task 3): hookEnv, over the roster the core installs from its roles spec at start
const dist = join(naila, 'packages/harness/dist')
// an asked run's HARNESS_CAPS lacks these (naila compileClaudeCode): imported from the built dist, since pure-core phase 3
// generates the list from the service declarations (no literal left in the source)
const { ASKED_RUN_CAPS: askedCaps } = await import(join(dist, 'floor/policy.js'))
if (!Array.isArray(askedCaps) || !askedCaps.length || !askedCaps.every((x) => typeof x === 'string')) { bad(`could not read naila ASKED_RUN_CAPS from ${dist}/floor/policy.js: build naila first (npm run build)`); process.exit(1) }
const { installRoster, rosterFrom } = await import(join(dist, 'roster.js'))
const { parseWorkerSpecs } = await import(join(dist, 'workers-spec.js'))
const { hookEnv } = await import(join(dist, 'floor/hook-env.js'))
const { CAPABILITY_IDS } = await import(join(dist, 'capabilities.js'))
if (typeof hookEnv !== 'function') { bad(`naila's built ${dist}/floor/hook-env.js has no hookEnv: build naila first (npm run build)`); process.exit(1) }
// the cases' own role fixtures (cases.json `roles`, a roles spec v5), as naila's floor-conformance.test.ts installs them
if (!roles || !Array.isArray(roles.roles)) { bad(`${casesFile} has no role fixtures (roles): naila predates pure-core phase 2`); process.exit(1) }
installRoster(rosterFrom(parseWorkerSpecs(JSON.stringify(roles), () => '')))
// pure-core phase 4: the core's policy (hookEnv -> compile, policy) reads the installed profile; the one the chart renders
// for production, as the core installs it at start (main.ts: parseSetup, the requests beside it, then installSetup)
const setupJs = join(dist, 'setup.js')
if (!existsSync(setupJs)) { bad(`naila's built ${setupJs} is missing: build naila first (npm run build)`); process.exit(1) }
const { parseSetup, installSetup, profile } = await import(setupJs)
const setupFile = join(configDir, 'harness-setup.json')
try { installSetup(parseSetup(readFileSync(setupFile, 'utf8'), setupFile, (name) => readFileSync(join(configDir, name), 'utf8'))) }
catch (e) { bad(`naila's parseSetup refuses the prod render's setup: ${e.message}`); process.exit(1) }
// the write guard's root under the phase root: vault-mcp's layout of the profile's paths, as harness-start.sh takes it
const { vaultLayout } = await import(join(naila, 'packages/vault-mcp/dist/layout.js'))
const WS = vaultLayout(profile().paths).workspaces
if (WS !== 'Naila/Workspace') bad(`the prod profile's workspace root is ${WS}, but the cases' tree (and $W) has Naila/Workspace`)
// the lead fixture: the write guard's homelab-only checks run as its run
const LEAD = roles.roles.find((r) => r.lead === true)?.id
if (typeof LEAD !== 'string') { bad('the role fixtures have no lead'); process.exit(1) }

// the commands as the chart renders them (what the runs below reproduce with T's roots)
const start = readFileSync(join(FILES, 'harness-start.sh'), 'utf8'), claudeYaml = readFileSync(join(repo, 'helm/assistant/templates/claude.yaml'), 'utf8')
const WRITE_MATCHER = '^(Write|Edit|MultiEdit|NotebookEdit|mcp__vault__write_inbox|mcp__vault__append_daily|mcp__vault__workers_write|mcp__finance-notes__.*)$'
for (const [file, text, s] of [
  ['harness-start.sh', start, 'matcher: "Read|Glob|Grep", hooks: [{ type: "command", command: `node /config/read-guard.mjs --by-origin --accounts-root /home/claude/.claude-accounts --private-root ${root}/Private --core-reads ${coreReads} || exit 2`, timeout: 30, onFailure: "block" }]'],
  ['harness-start.sh', start, 'const rguard = `node /config/read-guard.mjs --by-origin --accounts-root /home/claude/.claude-accounts --private-root ${root}/Private --core-reads ${coreReads} || exit 2`'],
  ['harness-start.sh', start, 'spawnSync(process.execPath, [guard, "--by-origin", "--accounts-root", "/home/claude/.claude-accounts", "--private-root", pr]'],
  ['harness-start.sh', start, 'matcher: "mcp__docs__convert", hooks: [{ type: "command", command: `node ${grant} --by-caps --uploads ${uploads} --root ${root} --private-root ${root}/Private --core-reads ${coreReads}${docsDesk}${docsExclude} || exit 2`, timeout: 30, onFailure: "block" }]'],
  ['harness-start.sh', start, '"${HARNESS_DESK_ROOT:-}" "http://127.0.0.1:$CORE_TOOLS_PORT/core-reads"'],
  ['harness-start.sh', start, 'const docsExclude = excluded.length ? ` --exclude ${excluded.map((x) => `${root}/${x}`).join(",")}` : ""'],
  ['harness-start.sh', start, 'const docsDesk = desk ? ` --desk ${desk}` : ""'],
  ['harness-start.sh', start, `matcher: "${WRITE_MATCHER}", hooks: [{ type: "command", command: \`node /config/harness-write-guard.mjs --root \${root}/\${workspaces} --private-root \${root}/Private --core-reads \${coreReads} || exit 2\`, timeout: 30, onFailure: "block" }]`],
  ['harness-start.sh', start, 'matcher: "WebFetch|WebSearch", hooks: [{ type: "command", command: "node /config/web-guard.mjs --by-worker || exit 2", timeout: 30, onFailure: "block" }]'],
  ['claude.yaml', claudeYaml, '"matcher": "WebFetch|WebSearch", "hooks": [{ "type": "command", "command": "node /config/web-guard.mjs" }]'],
]) if (!text.includes(s)) bad(`${file} no longer renders ${s}`)
// Downloads Part C fix round, I1: each guard names its own 15 s deadline (refusing with exit 2, checked below by running it),
// armed before its input is read and never unref'd, so a guard that has decided ends by its own exit
for (const g of ['read-guard.mjs', 'docs-grant.mjs', 'harness-write-guard.mjs', 'web-guard.mjs']) {
  const src = readFileSync(join(FILES, g), 'utf8'), at = src.indexOf('\nconst DEADLINE_MS = 15000\n'), stdin = src.indexOf('for await (const chunk of process.stdin)')
  if (at < 0 || src.indexOf('\nconst DEADLINE_MS', at + 1) >= 0) bad(`${g} has no one DEADLINE_MS of 15000`)
  else if (stdin >= 0 && stdin < at) bad(`${g} arms its deadline after it reads its input`)
  if (/DEADLINE_MS\)\.unref\(\)/.test(src)) bad(`${g}'s deadline is unref'd`)
}

// Security review I1, piece 2b: the harness's read hooks ask the core before a read runs (POST /core-reads, the run's token
// as X-Run-Token, {tool, input: its file_path, path and pattern alone, cwd}) and let it run only on 200 with decision allow.
// The stub core (core-stub.mjs, its own process: the hooks run under spawnSync) answers by token; each case runs with a
// token of kind allow, so it reaches its verdict as before, and the log says what the hook asked.
const coreLog = join(mkdtempSync(join(tmpdir(), 'corelog-')), 'log')
writeFileSync(coreLog, '')
const coreProc = spawn(process.execPath, [coreStub], { env: { PATH: process.env.PATH, STUB_CORE_LOG: coreLog }, stdio: ['ignore', 'pipe', 'inherit'] })
const corePort = await new Promise((resolve, reject) => { coreProc.stdout.once('data', (x) => resolve(Number(String(x).trim()))); coreProc.once('exit', () => reject(new Error('the stub core did not start'))) })
const CORE = `http://127.0.0.1:${corePort}/core-reads`
process.on('exit', () => coreProc.kill('SIGKILL'))
const coreAsks = (token) => readFileSync(coreLog, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l)).filter((x) => x.token === token)
// the tools the hooks ask about (naila HOOK_READS), and the question's input: file_path, path and pattern alone, as given
const ASKED = new Set(['Read', 'Glob', 'Grep', 'Edit', 'MultiEdit', 'mcp__docs__convert'])
const question = (tool, input, cwd) => ({ tool, input: Object.fromEntries(['file_path', 'path', 'pattern'].filter((k) => Object.hasOwn(input ?? {}, k)).map((k) => [k, input[k]])), cwd })
// what the hook asked the core under `token`: one POST /core-reads with the question when it let a read through, none
// otherwise (a local deny stays a deny, and the core is asked only when the hook's own checks would allow)
const askedRight = (token, tool, input, cwd, allowed) => {
  const got = coreAsks(token), wantOne = allowed && ASKED.has(tool)
  if (!wantOne) return got.length === 0 ? undefined : `asked the core ${got.length} time(s), want none`
  if (got.length !== 1) return `asked the core ${got.length} time(s), want once`
  const [a] = got, q = question(tool, input, cwd)
  if (a.method !== 'POST' || a.url !== '/core-reads' || a.type !== 'application/json' || a.auth !== undefined) return `asked ${a.method} ${a.url} (${a.type}, auth ${a.auth}), want POST /core-reads as JSON, no bearer`
  if (a.body !== JSON.stringify(q)) return `asked ${a.body}, want ${JSON.stringify(q)}`
  return undefined
}

// One tree for every case: no hook writes into it (the web guard writes only into its case's own slots folder), and
// docs-grant's only change (its chmod) touches the literal /home/claude/.claude/uploads, never this tree, so no case can
// see another's leftovers.
const t = realpathSync(mkdtempSync(join(tmpdir(), 'floor-')))
for (const d of tree.dirs) mkdirSync(join(t, d), { recursive: true })
for (const [f, text] of Object.entries(tree.files)) writeFileSync(join(t, f), text)
for (const [f, target] of Object.entries(tree.hardlinks)) linkSync(join(t, target), join(t, f))
for (const [f, target] of Object.entries(tree.symlinks)) { mkdirSync(dirname(join(t, f)), { recursive: true }); symlinkSync(join(t, target), join(t, f)) }
const mount = join(t, tree.mount), uploads = join(t, tree.uploads)

// workers by plan Task 13: every hook takes --private-root <phase root>/Private (the core's policy default, PolicyContext
// privateRoot), at harness-start.sh's fixed position: after --by-origin, after --root, after --root and before --desk/--exclude
// multi-account Task 8: the read guard takes the accounts home (--accounts-root) right after --by-origin
const ACCOUNTS = '/home/claude/.claude-accounts'
const hookArgs = (c, root, exclude, desk, up = uploads, acc = ACCOUNTS) => {
  // piece 2b: each vault hook names the core's /core-reads right after --private-root, as harness-start.sh renders it
  const pr = ['--private-root', `${root}/Private`, '--core-reads', CORE]
  switch (c.claude) {
    case 'hook:read-guard': return ['read-guard.mjs', '--by-origin', '--accounts-root', acc, ...pr]
    case 'hook:write-guard': return ['harness-write-guard.mjs', '--root', `${root}/${WS}`, ...pr]
    // file actions: the desk (HARNESS_DESK_ROOT) after --root and before --exclude, as harness-start.sh renders it
    case 'hook:docs-grant': return ['docs-grant.mjs', '--by-caps', '--uploads', up, '--root', root, ...pr, ...(desk ? ['--desk', desk] : []), ...(exclude.length ? ['--exclude', exclude.map((x) => `${root}/${x}`).join(',')] : [])]
    case 'hook:web-guard': return ['web-guard.mjs', '--by-worker']
  }
}
const subst = (v, tok) => typeof v === 'string' ? v.replace(/\$[VUWHSDKA]/g, (m) => tok[m] ?? m)
  : Array.isArray(v) ? v.map((x) => subst(x, tok)) : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, subst(x, tok)])) : v
// a fresh slots folder holding `used` slots ({search?, open?}), plus the researched marker when asked
const slotsWith = (used = {}, researched = false) => {
  const d = mkdtempSync(join(tmpdir(), 'slots-'))
  for (const kind of ['search', 'open']) for (let n = 1; n <= (used[kind] ?? 0); n++) writeFileSync(join(d, `${kind}-${n}`), '')
  if (researched) writeFileSync(join(d, WEB_RESEARCHED_MARKER), '')
  return d
}
const slotCount = (d) => {
  const names = readdirSync(d), of = (kind) => names.filter((x) => new RegExp(`^${kind}-\\d+$`).test(x)).length
  return { search: of('search'), open: of('open') }
}
const out = (r) => { try { return JSON.parse(r.stdout).hookSpecificOutput } catch { return undefined } }
// the web guard as the harness runs it, with the stub resolver; `dns` the stub table. The names it looked up come back too.
const webRun = (args, env, input, dns = {}, cwd = t) => {
  const log = join(mkdtempSync(join(tmpdir(), 'dnslog-')), 'log')
  writeFileSync(log, '')
  const r = spawnSync(process.execPath, ['--import', stub, join(FILES, 'web-guard.mjs'), ...args], { cwd, input,
    env: { PATH: process.env.PATH, STUB_DNS: JSON.stringify(dns), STUB_DNS_LOG: log, ...env }, encoding: 'utf8', timeout: 20000 })
  return { ...r, lookups: readFileSync(log, 'utf8').split('\n').filter(Boolean) }
}
const sameSet = (a, b) => JSON.stringify([...new Set(a)].sort()) === JSON.stringify([...new Set(b)].sort())

let n = 0, agree = 0
for (const c of cases.filter((x) => x.claude.startsWith('hook:'))) {
  n++
  const ph = tree.phases[c.run.phase], root = join(t, ph.root)
  // only the real phase passes VAULT_EXCLUDE to the docs grant (harness-start.sh)
  const exclude = c.run.phase === 'real' ? ph.exclude : []
  const cwd = join(t, tree.work, c.run.role)
  // the path tokens, as cases.json's `about` defines them ($S: Claude Code's project slug of the cwd)
  const tok = { $V: mount, $U: uploads, $W: posix.join(root, 'Naila', 'Workspace', c.run.role), $H: tree.home, $S: cwd.replace(/[^a-zA-Z0-9]/g, '-') }
  const [hook, ...args] = hookArgs(c, root, exclude)
  const unknownCap = c.run.on.find((x) => !CAPABILITY_IDS.includes(x))
  if (unknownCap !== undefined) { bad(`${c.id} ${c.what}: ${unknownCap} is not a capability`); continue }
  const caps = CAPABILITY_IDS.filter((x) => c.run.on.includes(x) && !(c.run.asked && askedCaps.includes(x))).join(',')
  // the case's policy context, as naila's floor-conformance.test.ts ctxFor builds it
  const ctx = { phase: c.run.phase, vaultRoot: root, vaultMount: mount, vaultExclude: ph.exclude, uploadsRoot: uploads, workRoot: join(t, tree.work), claudeHome: tree.home }
  let core
  try { core = hookEnv({ worker: c.run.role, on: c.run.on, ...(c.run.origin === undefined ? {} : { origin: c.run.origin }), asked: c.run.asked }, ctx) }
  catch (e) { bad(`${c.id} ${c.what}: hookEnv throws: ${e.message}`); continue }
  if (core.HARNESS_CAPS !== caps) { bad(`${c.id}: HARNESS_CAPS drift (hookEnv ${JSON.stringify(core.HARNESS_CAPS)}, the case's ${JSON.stringify(caps)})`); continue }
  const slots = slotsWith(c.web?.used)
  const token = `allow:${c.id}`
  const env = { PATH: process.env.PATH, ...core, HARNESS_WEB_SLOTS: slots, HARNESS_RUN_TOKEN: token }
  const input = JSON.stringify({ tool_name: c.tool, tool_input: subst(c.input, tok), cwd })
  const want = c.hook ?? c.expect
  // in the run's cwd, as Claude Code runs a hook command
  const r = c.claude === 'hook:web-guard' ? webRun(args, env, input, c.web?.dns ?? {}, cwd)
    : spawnSync(process.execPath, [join(FILES, hook), ...args], { cwd, input, env, encoding: 'utf8', timeout: 20000 })
  if (r.status !== 0) { bad(`${c.id} ${c.what}: ${hook} exited ${r.status}: ${(r.stderr ?? '').trim().split('\n').pop()}`); continue }
  const denied = /"permissionDecision":"deny"/.test(r.stdout)
  if (denied !== (want === 'deny')) { bad(`${c.id} ${c.what}: ${hook} ${denied ? 'denies' : 'does not deny'} (want ${want}) ${r.stdout.trim()}`); continue }
  if (c.claude !== 'hook:web-guard') { const why = askedRight(token, c.tool, subst(c.input, tok), cwd, !denied); if (why) { bad(`${c.id} ${c.what}: ${hook} ${why}`); continue } }
  if (c.claude === 'hook:web-guard') {
    const o = out(r), why = []
    if (o?.permissionDecision !== want) why.push(`decision ${o?.permissionDecision}, want ${want}`)
    if (want === 'deny' && o?.permissionDecisionReason !== WEB_TEXT[c.reason]) why.push(`reason ${JSON.stringify(o?.permissionDecisionReason)}, want WEB_TEXT.${c.reason} ${JSON.stringify(WEB_TEXT[c.reason])}`)
    if (!sameSet(r.lookups, c.web?.lookups ?? [])) why.push(`looked up ${JSON.stringify(r.lookups)}, want ${JSON.stringify(c.web?.lookups ?? [])}`)
    const kind = c.tool === 'WebSearch' ? 'search' : 'open', got = slotCount(slots)
    const wantSlots = { search: c.web?.used?.search ?? 0, open: c.web?.used?.open ?? 0 }
    if (want === 'allow') wantSlots[kind]++
    if (JSON.stringify(got) !== JSON.stringify(wantSlots)) why.push(`slots ${JSON.stringify(got)}, want ${JSON.stringify(wantSlots)}`)
    if (why.length) { bad(`${c.id} ${c.what}: web-guard.mjs ${why.join('; ')}`); continue }
  }
  agree++
  if (c.hook !== undefined) console.log(`OK: ${c.id} ${c.what}: ${hook} ${want}s it, the core denies it (${c.ruling})`)
}
console.log(`${agree}/${n} hook cases agree`)

// File actions Task 17: production's docs hook carries --desk (HARNESS_DESK_ROOT). Every docs-grant case of cases.json gives
// the same verdict with it (a desk the case's run has no root under changes nothing), and cases-desk.json's cases (naila
// Task 10: a run's own desk, another worker's, a link, a hard link, a test-origin run's _test desk, files.read off) run
// through the hook with --desk, in cases.json's tree plus their own desk part, each agreeing with its expectation and with the
// core's port (grantDocs on the case's policy, deskRoot set).
const deskFile = join(dirname(casesFile), 'cases-desk.json')
let dn = 0, dagree = 0
if (!existsSync(deskFile)) bad(`no desk cases at ${deskFile}: naila predates file actions (Task 10)`)
else {
  const { policyFor } = await import(join(dist, 'floor/policy.js'))
  const { grantDocs } = await import(join(dist, 'floor/docs-grant.js'))
  const { NOT_AVAILABLE } = await import(join(dist, 'capabilities.js'))
  // the test channels, as the core installs them from the rendered HARNESS_CHANNELS at start (main.ts)
  const { installTestChannels } = await import(join(dist, 'channel-kinds.js'))
  installTestChannels(JSON.parse(readFileSync(join(configDir, 'harness-channels.json'), 'utf8')).filter((x) => x.kind === 'test').map((x) => x.name))
  const D = JSON.parse(readFileSync(deskFile, 'utf8'))
  // the docs cases of cases.json, with --desk at a desk no run's roots reach: the same verdicts
  for (const c of cases.filter((x) => x.claude === 'hook:docs-grant')) {
    dn++
    const ph = tree.phases[c.run.phase], root = join(t, ph.root), exclude = c.run.phase === 'real' ? ph.exclude : []
    const cwd = join(t, tree.work, c.run.role)
    const tok = { $V: mount, $U: uploads, $W: posix.join(root, 'Naila', 'Workspace', c.run.role), $H: tree.home, $S: cwd.replace(/[^a-zA-Z0-9]/g, '-') }
    const ctx = { phase: c.run.phase, vaultRoot: root, vaultMount: mount, vaultExclude: ph.exclude, uploadsRoot: uploads, workRoot: join(t, tree.work), claudeHome: tree.home }
    const core = hookEnv({ worker: c.run.role, on: c.run.on, ...(c.run.origin === undefined ? {} : { origin: c.run.origin }), asked: c.run.asked }, ctx)
    const [hook, ...args] = hookArgs(c, root, exclude, join(t, 'desk'))
    const r = spawnSync(process.execPath, [join(FILES, hook), ...args], { cwd, input: JSON.stringify({ tool_name: c.tool, tool_input: subst(c.input, tok), cwd }), env: { PATH: process.env.PATH, ...core, HARNESS_RUN_TOKEN: `allow:desk:${c.id}` }, encoding: 'utf8', timeout: 20000 })
    const denied = /"permissionDecision":"deny"/.test(r.stdout)
    if (r.status !== 0 || denied !== ((c.hook ?? c.expect) === 'deny')) { bad(`${c.id} ${c.what}: with --desk, docs-grant.mjs ${denied ? 'denies' : 'does not deny'} (exit ${r.status}), want ${c.hook ?? c.expect} as without it`); continue }
    dagree++
  }
  // the desk cases' tree: cases.json's, then their own desk part (their links point into both)
  const td = realpathSync(mkdtempSync(join(tmpdir(), 'floor-desk-')))
  for (const part of [tree, D.tree]) {
    for (const d of part.dirs ?? []) mkdirSync(join(td, d), { recursive: true })
    for (const [f, text] of Object.entries(part.files ?? {})) { mkdirSync(dirname(join(td, f)), { recursive: true }); writeFileSync(join(td, f), text) }
    for (const [f, target] of Object.entries(part.hardlinks ?? {})) linkSync(join(td, target), join(td, f))
    for (const [f, target] of Object.entries(part.symlinks ?? {})) { mkdirSync(dirname(join(td, f)), { recursive: true }); symlinkSync(join(td, target), join(td, f)) }
  }
  const dmount = join(td, tree.mount), duploads = join(td, tree.uploads), desk = join(td, D.tree.desk)
  for (const c of D.cases) {
    dn++
    if (c.claude !== 'hook:docs-grant' || c.tool !== 'mcp__docs__convert' || !['allow', 'deny'].includes(c.expect)) { bad(`${c.id}: a desk case must be a docs-grant case with an expectation`); continue }
    const ph = tree.phases[c.run.phase], root = join(td, ph.root), exclude = c.run.phase === 'real' ? ph.exclude : []
    const cwd = join(td, tree.work, c.run.role)
    const tok = { $V: dmount, $U: duploads, $W: posix.join(root, 'Naila', 'Workspace', c.run.role), $H: tree.home, $S: cwd.replace(/[^a-zA-Z0-9]/g, '-'), $D: desk }
    const input = subst(c.input, tok)
    if (/\$[A-Za-z]/.test(JSON.stringify(input))) { bad(`${c.id} ${c.what}: a path token is left in ${JSON.stringify(input)}`); continue }
    const ctx = { phase: c.run.phase, vaultRoot: root, vaultMount: dmount, vaultExclude: ph.exclude, uploadsRoot: duploads, workRoot: join(td, tree.work), claudeHome: tree.home, deskRoot: desk }
    const run = { worker: c.run.role, on: c.run.on, ...(c.run.origin === undefined ? {} : { origin: c.run.origin }), asked: c.run.asked }
    let core, policy
    try {
      core = hookEnv(run, ctx)
      const on = new Set(run.on)
      const stub = { state: () => Object.fromEntries([...CAPABILITY_IDS.map((x) => [x, on.has(x) ? 'on' : 'off']), ...NOT_AVAILABLE.map((x) => [x, 'unavailable'])]), servers: () => [] }
      policy = policyFor(run.worker, stub, ctx, { ...(run.origin === undefined ? {} : { origin: run.origin }), asked: run.asked })
    } catch (e) { bad(`${c.id} ${c.what}: the core's policy throws: ${e.message}`); continue }
    const port = await grantDocs(policy, input.path)
    const args = ['--by-caps', '--uploads', duploads, '--root', root, '--private-root', `${root}/Private`, '--core-reads', CORE, '--desk', desk, ...(exclude.length ? ['--exclude', exclude.map((x) => `${root}/${x}`).join(',')] : [])]
    const r = spawnSync(process.execPath, [join(FILES, 'docs-grant.mjs'), ...args], { cwd, input: JSON.stringify({ tool_name: c.tool, tool_input: input, cwd }), env: { PATH: process.env.PATH, ...core, HARNESS_RUN_TOKEN: `allow:dk:${c.id}` }, encoding: 'utf8', timeout: 20000 })
    if (r.status !== 0) { bad(`${c.id} ${c.what}: docs-grant.mjs exited ${r.status}`); continue }
    const hook = /"permissionDecision":"deny"/.test(r.stdout) ? 'deny' : 'allow', theirs = port.ok ? 'allow' : 'deny'
    if (hook !== c.expect || theirs !== c.expect) { bad(`${c.id} ${c.what}: docs-grant.mjs --desk ${hook}s, the port ${theirs}s, want ${c.expect} ${r.stdout.trim()} ${port.reason ?? ''}`); continue }
    // without --desk a desk root is outside --root: the hook denies the case (it fails closed, as it did before the desk)
    const r0 = spawnSync(process.execPath, [join(FILES, 'docs-grant.mjs'), ...args.filter((a, i) => a !== '--desk' && args[i - 1] !== '--desk')], { cwd, input: JSON.stringify({ tool_name: c.tool, tool_input: input, cwd }), env: { PATH: process.env.PATH, ...core, HARNESS_RUN_TOKEN: `allow:dk0:${c.id}` }, encoding: 'utf8', timeout: 20000 })
    if (!/"permissionDecision":"deny"/.test(r0.stdout) && (core.HARNESS_DOCS_ROOTS ?? '').split(',').some((e) => e.startsWith(`${desk}/`))) { bad(`${c.id} ${c.what}: without --desk docs-grant.mjs lets a desk root through`); continue }
    dagree++
  }
}
console.log(`${dagree}/${dn} desk checks agree (cases.json's docs cases with --desk, and cases-desk.json through the hook and the port)`)

// Workers by plan Task 13: the chart hooks deny every cases-private.json case the port denies. naila Task 11's private folder
// cases (beside cases.json; its own role fixtures: chief the lead, ledger, and keeper, a private role) run through their hook
// with --private-root, in cases.json's tree plus their own part (Private/ at the real phase's root), with the core's env for
// the case's run (hookEnv: HARNESS_PRIVATE_OWN for keeper's alone), each agreeing with its expectation and with the core's
// port of the hook (decidePath, the search-root rule, grantDocs on the case's policy, as naila's floor-model.ts port runs
// them); where the port refuses with a private text (PRIVATE_SEARCH_REFUSAL, PRIVATE_REFUSAL) the hook gives it word for word.
const privFile = join(dirname(casesFile), 'cases-private.json')
let pn = 0, pagree = 0
if (!existsSync(privFile)) bad(`no private folder cases at ${privFile}: naila predates workers by plan Task 11`)
else {
  const { policyFor } = await import(join(dist, 'floor/policy.js'))
  const { grantDocs } = await import(join(dist, 'floor/docs-grant.js'))
  const { NOT_AVAILABLE } = await import(join(dist, 'capabilities.js'))
  const { decidePath, expandHome, patternRefusal, privateSearchRefusal, searchRootOf, PRIVATE_SEARCH_REFUSAL, PRIVATE_REFUSAL } = await import(join(dist, 'floor/paths.js'))
  const { uninstallRosterForTests } = await import(join(dist, 'roster.js'))
  if (typeof PRIVATE_SEARCH_REFUSAL !== 'string' || typeof PRIVATE_REFUSAL !== 'string') { bad(`naila's built ${dist}/floor/paths.js has no private texts: build naila first`); process.exit(1) }
  const P = JSON.parse(readFileSync(privFile, 'utf8'))
  // fix round 1 of batch D (C1): an upload the owner sent a private role lies in its folder (Private/<id>/Uploads/): the cases
  // hold the other roles' Read, Glob and docs on one (denied) and the owner's Read and docs (allowed); (minor 1) and a private
  // role's write into the shared workspace under its id (denied: its workspace is its own folder)
  const upl = P.cases.filter((c) => c.claude.startsWith('hook:') && JSON.stringify(c.input).includes('/Uploads'))
  const want = ['Glob:chief:deny', 'Read:chief:deny', 'Read:keeper:allow', 'Read:ledger:deny', 'mcp__docs__convert:chief:deny', 'mcp__docs__convert:keeper:allow']
  if (JSON.stringify(upl.map((c) => `${c.tool}:${c.run.role}:${c.expect}`).sort()) !== JSON.stringify(want)) bad(`${privFile}: the private upload cases are ${JSON.stringify(upl.map((c) => c.id))}, want ${want.join(', ')}`)
  if (!P.cases.some((c) => c.claude === 'hook:write-guard' && c.run.role === 'keeper' && c.expect === 'deny' && /^\$W\//.test(c.input.file_path ?? ''))) bad(`${privFile}: no case of the private role writing into the shared workspace under its id (hook:write-guard, deny)`)
  // fix round 2 of batch D: (1) an upload waits for its turn in <uploads root>/_pending/<channel>/<id>/, which no hook opens
  // to any role (the private one's included); (2) a run reads only its own session's tool-results, so chief and ledger can't
  // read keeper's ($K: the project slug of keeper's cwd)
  const pend = P.cases.filter((c) => c.claude.startsWith('hook:') && JSON.stringify(c.input).includes('/_pending'))
  const wantPend = ['Glob:chief:deny', 'Grep:chief:deny', 'Read:chief:deny', 'Read:keeper:deny', 'mcp__docs__convert:chief:deny', 'mcp__docs__convert:keeper:deny']
  if (JSON.stringify(pend.map((c) => `${c.tool}:${c.run.role}:${c.expect}`).sort()) !== JSON.stringify(wantPend)) bad(`${privFile}: the pending upload hook cases are ${JSON.stringify(pend.map((c) => c.id))}, want ${wantPend.join(', ')}`)
  const tr = P.cases.filter((c) => JSON.stringify(c.input).includes('tool-results'))
  if (JSON.stringify(tr.map((c) => `${c.tool}:${c.run.role}:${c.expect}:${c.claude}:${c.input.file_path}`).sort()) !== JSON.stringify(['chief', 'ledger'].map((w) => `Read:${w}:deny:hook:read-guard:$H/projects/$K/s1/tool-results/t.txt`)))
    bad(`${privFile}: the tool-results cases are ${JSON.stringify(tr.map((c) => c.id))}, want chief's and ledger's Read of keeper's (hook:read-guard, deny)`)
  // private files, Part 3: a private role's desk job folders are its own: the docs grant opens keeper's own desk to keeper
  // alone, and keeper no other role's desk (its Read and Grep cases are the settings', which naila's private-floor.test.ts
  // runs: no hook decides a desk read)
  if (P.tree.desk !== 'desk') bad(`${privFile}: its tree has no desk (private files, Part 3)`)
  const dk = P.cases.filter((c) => c.claude.startsWith('hook:') && JSON.stringify(c.input).includes('$D/'))
  const wantDesk = ['mcp__docs__convert:chief:deny:keeper', 'mcp__docs__convert:keeper:allow:keeper', 'mcp__docs__convert:keeper:deny:chief']
  if (JSON.stringify(dk.map((c) => `${c.tool}:${c.run.role}:${c.expect}:${JSON.stringify(c.input).includes('$D/keeper') ? 'keeper' : 'chief'}`).sort()) !== JSON.stringify(wantDesk))
    bad(`${privFile}: the private desk hook cases are ${JSON.stringify(dk.map((c) => c.id))}, want ${wantDesk.join(', ')}`)
  const privRole = (P.roles.roles ?? []).find((r) => r.private === true)?.id
  if (privRole !== 'keeper') bad(`${privFile}: the private role is ${privRole}, want keeper`)
  uninstallRosterForTests(); installRoster(rosterFrom(parseWorkerSpecs(JSON.stringify(P.roles), () => '')))
  const tp = realpathSync(mkdtempSync(join(tmpdir(), 'floor-private-')))
  for (const part of [tree, P.tree]) {
    for (const d of part.dirs ?? []) mkdirSync(join(tp, d), { recursive: true })
    for (const [f, text] of Object.entries(part.files ?? {})) { mkdirSync(dirname(join(tp, f)), { recursive: true }); writeFileSync(join(tp, f), text) }
    for (const [f, target] of Object.entries(part.hardlinks ?? {})) linkSync(join(tp, target), join(tp, f))
    for (const [f, target] of Object.entries(part.symlinks ?? {})) { mkdirSync(dirname(join(tp, f)), { recursive: true }); symlinkSync(join(tp, target), join(tp, f)) }
  }
  const pmount = join(tp, tree.mount), puploads = join(tp, tree.uploads), pdesk = P.tree.desk === undefined ? undefined : join(tp, P.tree.desk)
  // fix round 2 of batch D: read-guard judges ~/.claude by real paths, and /home may be a link on the machine running this
  // (as render-modes.sh does): the private cases run a copy of it with a real temp folder in place of /home/claude, and the
  // core's claude home there too
  const hc = realpathSync(mkdtempSync(join(tmpdir(), 'floor-home-'))), phome = `${hc}/.claude`
  const rgDir = mkdtempSync(join(tmpdir(), 'floor-rg-'))
  writeFileSync(join(rgDir, 'read-guard.mjs'), readFileSync(join(FILES, 'read-guard.mjs'), 'utf8').replaceAll('\\/home\\/claude', hc.replaceAll('/', '\\/')).replaceAll('/home/claude', hc))
  const hookFile = (hook) => hook === 'read-guard.mjs' ? join(rgDir, hook) : join(FILES, hook)
  // naila floor-model.ts port(): the core's decision on a hook case
  const port = async (c, p, i, cwd) => {
    switch (c.claude) {
      case 'hook:read-guard': {
        if (c.tool === 'Read') return decidePath(p, 'read', String(i.file_path), cwd)
        const pattern = c.tool === 'Glob' ? i.pattern : i.glob
        const refused = pattern === undefined ? undefined : patternRefusal(pattern)
        if (refused) return { ok: false, reason: refused }
        let at = posix.resolve(cwd, expandHome(i.path ?? cwd))
        if (c.tool === 'Glob') { const segs = posix.resolve(at, expandHome(i.pattern)).split('/').slice(1), k = segs.findIndex((x) => /[*?]/.test(x)); at = `/${(k < 0 ? segs : segs.slice(0, k)).join('/')}` }
        const d = await decidePath(p, 'search', at, cwd)
        if (!d.ok) return d
        const why = await privateSearchRefusal(p, searchRootOf(c.tool, i, cwd), cwd)
        return why ? { ok: false, reason: why } : d
      }
      case 'hook:write-guard': return decidePath(p, 'write', String(i.file_path))
      case 'hook:docs-grant': return grantDocs(p, i.path)
    }
  }
  const reasonOf = (r) => { try { return JSON.parse(r.stdout).hookSpecificOutput?.permissionDecisionReason } catch { return undefined } }
  const session = (slug, id = 's1') => ({ session_id: id, transcript_path: `${phome}/projects/${slug}/${id}.jsonl` })
  for (const c of P.cases.filter((x) => x.claude.startsWith('hook:'))) {
    pn++
    const ph = tree.phases[c.run.phase], root = join(tp, ph.root), exclude = c.run.phase === 'real' ? ph.exclude : []
    const cwd = join(tp, tree.work, c.run.role)
    const tok = { $V: pmount, $U: puploads, $W: posix.join(root, 'Naila', 'Workspace', c.run.role), $H: phome, $S: cwd.replace(/[^a-zA-Z0-9]/g, '-'),
      $K: join(tp, tree.work, 'keeper').replace(/[^a-zA-Z0-9]/g, '-'), ...(pdesk === undefined ? {} : { $D: pdesk }) }
    const input = subst(c.input, tok)
    if (/\$[A-Za-z]/.test(JSON.stringify(input))) { bad(`${c.id} ${c.what}: a path token is left in ${JSON.stringify(input)}`); continue }
    const ctx = { phase: c.run.phase, vaultRoot: root, vaultMount: pmount, vaultExclude: ph.exclude, uploadsRoot: puploads, workRoot: join(tp, tree.work), claudeHome: phome,
      ...(pdesk === undefined ? {} : { deskRoot: pdesk }) }
    const run = { worker: c.run.role, on: c.run.on, ...(c.run.origin === undefined ? {} : { origin: c.run.origin }), asked: c.run.asked }
    let core, policy
    try {
      core = hookEnv(run, ctx)
      const on = new Set(run.on)
      const stub = { state: () => Object.fromEntries([...CAPABILITY_IDS.map((x) => [x, on.has(x) ? 'on' : 'off']), ...NOT_AVAILABLE.map((x) => [x, 'unavailable'])]), servers: () => [] }
      policy = policyFor(run.worker, stub, ctx, { ...(run.origin === undefined ? {} : { origin: run.origin }), asked: run.asked })
    } catch (e) { bad(`${c.id} ${c.what}: the core's policy throws: ${e.message}`); continue }
    const theirs = await port(c, policy, input, cwd)
    const [hook, ...args] = hookArgs(c, root, exclude, pdesk, puploads, `${hc}/.claude-accounts`)
    // the hook input as Claude Code gives it: the session's id and transcript (~/.claude/projects/<cwd's slug>/<id>.jsonl)
    const r = spawnSync(process.execPath, [hookFile(hook), ...args], { cwd, input: JSON.stringify({ tool_name: c.tool, tool_input: input, cwd, ...session(tok.$S) }),
      env: { PATH: process.env.PATH, ...core, HARNESS_WEB_SLOTS: slotsWith(), HARNESS_RUN_TOKEN: `allow:priv:${c.id}` }, encoding: 'utf8', timeout: 20000 })
    if (r.status !== 0) { bad(`${c.id} ${c.what}: ${hook} exited ${r.status}: ${(r.stderr ?? '').trim().split('\n').pop()}`); continue }
    const want = c.hook ?? c.expect, mine = /"permissionDecision":"deny"/.test(r.stdout) ? 'deny' : 'allow', portV = theirs.ok ? 'allow' : 'deny'
    if (mine !== want || portV !== want) { bad(`${c.id} ${c.what}: ${hook} ${mine}s, the port ${portV}s, want ${want} ${r.stdout.trim()} ${theirs.reason ?? ''}`); continue }
    if (want === 'deny' && [PRIVATE_SEARCH_REFUSAL, PRIVATE_REFUSAL].includes(theirs.reason) && reasonOf(r) !== theirs.reason) { bad(`${c.id} ${c.what}: ${hook} says ${JSON.stringify(reasonOf(r))}, the port ${JSON.stringify(theirs.reason)}`); continue }
    pagree++
  }
  // fix round 2 of batch D (homelab only: the core's port never opens tool-results, so the shared cases hold denials alone):
  // read-guard opens a run's own session's tool-results and nothing else, judged by Claude Code's hook input
  {
    const c = P.cases.find((x) => x.run.role === 'keeper' && x.claude === 'hook:read-guard'), ph = tree.phases[c.run.phase], root = join(tp, ph.root)
    const cwd = join(tp, tree.work, 'keeper'), slug = cwd.replace(/[^a-zA-Z0-9]/g, '-'), other = join(tp, tree.work, 'chief').replace(/[^a-zA-Z0-9]/g, '-')
    const ctx = { phase: c.run.phase, vaultRoot: root, vaultMount: pmount, vaultExclude: ph.exclude, uploadsRoot: puploads, workRoot: join(tp, tree.work), claudeHome: phome }
    const core = hookEnv({ worker: 'keeper', on: c.run.on, origin: c.run.origin, asked: false }, ctx)
    const [hook, ...args] = hookArgs(c, root, ph.exclude, undefined, puploads, `${hc}/.claude-accounts`)
    for (const [what, file, sess, want] of [
      ["its own session's saved output", `${phome}/projects/${slug}/s1/tool-results/t.txt`, session(slug), 'allow'],
      ["another session's of its own project", `${phome}/projects/${slug}/s2/tool-results/t.txt`, session(slug), 'deny'],
      ["the lead's", `${phome}/projects/${other}/s1/tool-results/t.txt`, session(slug), 'deny'],
      ['its own, without the session in the hook input', `${phome}/projects/${slug}/s1/tool-results/t.txt`, {}, 'deny'],
      ['its own, the transcript of another session', `${phome}/projects/${slug}/s1/tool-results/t.txt`, { session_id: 's1', transcript_path: `${phome}/projects/${slug}/s2.jsonl` }, 'deny'],
      ['its own, a transcript outside projects/', `${phome}/projects/${slug}/s1/tool-results/t.txt`, { session_id: 's1', transcript_path: `/tmp/${slug}/s1.jsonl` }, 'deny'],
      ['its own, a session id that is a path', `${phome}/projects/${slug}/s1/tool-results/t.txt`, { session_id: '../s1', transcript_path: `${phome}/projects/${slug}/../s1.jsonl` }, 'deny']]) {
      pn++
      const r = spawnSync(process.execPath, [hookFile(hook), ...args], { cwd, input: JSON.stringify({ tool_name: 'Read', tool_input: { file_path: file }, cwd, ...sess }),
        env: { PATH: process.env.PATH, ...core, HARNESS_RUN_TOKEN: 'allow:results' }, encoding: 'utf8', timeout: 20000 })
      const mine = r.status !== 0 ? `exit ${r.status}` : /"permissionDecision":"deny"/.test(r.stdout) ? 'deny' : 'allow'
      if (mine !== want) bad(`read-guard, keeper reads ${what}: ${mine}, want ${want}`)
      else pagree++
    }
  }
  // the rest of this script runs as cases.json's roles
  uninstallRosterForTests(); installRoster(rosterFrom(parseWorkerSpecs(JSON.stringify(roles), () => '')))
}
console.log(`${pagree}/${pn} private folder cases agree (cases-private.json through the hook and the port)`)

// Multi-account Task 8: the chart's read guard walls every further Claude account's dir (--accounts-root) as naila's core does.
// naila Task 7's cases-accounts.json (beside cases.json; cases.json's tree and roles, $A the literal accounts home's account
// `second`) runs every hook case through its hook, each agreeing with its expectation and with the core's port (floor-model.ts
// port(): decidePath given the case's session for the read guard, grantDocs for the docs grant). A16, the one allow, names the
// run's own session (its transcript under the account's dir): the hook must pass it as Claude Code's hook input does, and let
// it through by asking the core once.
const accFile = join(dirname(casesFile), 'cases-accounts.json')
let an = 0, aagree = 0
if (!existsSync(accFile)) bad(`no accounts cases at ${accFile}: naila predates multi-account Task 7`)
else {
  const { policyFor } = await import(join(dist, 'floor/policy.js'))
  const { grantDocs } = await import(join(dist, 'floor/docs-grant.js'))
  const { NOT_AVAILABLE, FLOOR_DENY } = await import(join(dist, 'capabilities.js'))
  const { decidePath, expandHome, patternRefusal, privateSearchRefusal, searchRootOf, ACCOUNTS_REFUSAL } = await import(join(dist, 'floor/paths.js'))
  if (typeof ACCOUNTS_REFUSAL !== 'string' || !ACCOUNTS_REFUSAL) { bad(`naila's built ${dist}/floor/paths.js has no ACCOUNTS_REFUSAL: build naila first`); process.exit(1) }
  const A = JSON.parse(readFileSync(accFile, 'utf8'))
  const hooks = A.cases.filter((x) => x.claude.startsWith('hook:')), agreed = []
  // the hook cases are these, A16 the one allow, with its transcript
  const wantHooks = ['A06:hook:read-guard:deny', 'A07:hook:read-guard:deny', 'A09:hook:read-guard:deny', 'A10:hook:read-guard:deny', 'A11:hook:read-guard:deny', 'A14:hook:docs-grant:deny', 'A16:hook:read-guard:allow',
    // account switch Task 7: the accounts settings file's temp and moved-aside copies, a grep of the accounts home, a glob of it
    // from the home down and its conversion (naila Task 4): the existing --accounts-root wall and the docs grant refuse them
    'A21:hook:read-guard:deny', 'A22:hook:read-guard:deny', 'A23:hook:read-guard:deny', 'A24:hook:read-guard:deny', 'A27:hook:docs-grant:deny',
    // brain pool Task 15: the same of the brain choices file (A33 to A39) and of its view (A45 to A51)
    'A33:hook:read-guard:deny', 'A34:hook:read-guard:deny', 'A35:hook:read-guard:deny', 'A36:hook:read-guard:deny', 'A39:hook:docs-grant:deny',
    'A45:hook:read-guard:deny', 'A46:hook:read-guard:deny', 'A47:hook:read-guard:deny', 'A48:hook:read-guard:deny', 'A51:hook:docs-grant:deny', 'A58:hook:read-guard:deny', 'A59:hook:read-guard:deny', 'A62:hook:docs-grant:deny']
  if (JSON.stringify(hooks.map((c) => `${c.id}:${c.claude}:${c.hook ?? c.expect}`).sort()) !== JSON.stringify(wantHooks)) bad(`${accFile}: the hook cases are ${JSON.stringify(hooks.map((c) => `${c.id}:${c.claude}:${c.hook ?? c.expect}`))}, want ${wantHooks.join(', ')}`)
  if (A.cases.filter((c) => c.transcript !== undefined).map((c) => c.id).join() !== 'A16') bad(`${accFile}: only A16 names a session (transcript)`)
  const portOf = async (c, p, i, cwd, session) => {
    if (c.claude === 'hook:docs-grant') return grantDocs(p, i.path)
    if (c.tool === 'Read') return decidePath(p, 'read', String(i.file_path), cwd, session)
    const pattern = c.tool === 'Glob' ? i.pattern : i.glob
    const refused = pattern === undefined ? undefined : patternRefusal(pattern)
    if (refused) return { ok: false, reason: refused }
    let at = posix.resolve(cwd, expandHome(i.path ?? cwd))
    if (c.tool === 'Glob') { const segs = posix.resolve(at, expandHome(i.pattern)).split('/').slice(1), k = segs.findIndex((x) => /[*?]/.test(x)); at = `/${(k < 0 ? segs : segs.slice(0, k)).join('/')}` }
    const d = await decidePath(p, 'search', at, cwd, session)
    if (!d.ok) return d
    const why = await privateSearchRefusal(p, searchRootOf(c.tool, i, cwd), cwd)
    return why ? { ok: false, reason: why } : d
  }
  for (const c of hooks) {
    an++
    const ph = tree.phases[c.run.phase], root = join(t, ph.root), exclude = c.run.phase === 'real' ? ph.exclude : []
    const cwd = join(t, tree.work, c.run.role)
    const tok = { $V: mount, $U: uploads, $W: posix.join(root, 'Naila', 'Workspace', c.run.role), $H: tree.home, $S: cwd.replace(/[^a-zA-Z0-9]/g, '-'), $A: `${ACCOUNTS}/second` }
    const input = subst(c.input, tok), transcript = c.transcript === undefined ? undefined : subst(c.transcript, tok)
    if (/\$[A-Za-z]/.test(JSON.stringify([input, transcript ?? '']))) { bad(`${c.id} ${c.what}: a path token is left in ${JSON.stringify([input, transcript])}`); continue }
    const session = transcript === undefined ? undefined : { id: posix.basename(transcript, '.jsonl'), transcript }
    const ctx = { phase: c.run.phase, vaultRoot: root, vaultMount: mount, vaultExclude: ph.exclude, uploadsRoot: uploads, workRoot: join(t, tree.work), claudeHome: tree.home }
    const run = { worker: c.run.role, on: c.run.on, ...(c.run.origin === undefined ? {} : { origin: c.run.origin }), asked: c.run.asked }
    let core, policy
    try {
      core = hookEnv(run, ctx)
      const on = new Set(run.on)
      const stub = { state: () => Object.fromEntries([...CAPABILITY_IDS.map((x) => [x, on.has(x) ? 'on' : 'off']), ...NOT_AVAILABLE.map((x) => [x, 'unavailable'])]), servers: () => [] }
      policy = policyFor(run.worker, stub, ctx, { ...(run.origin === undefined ? {} : { origin: run.origin }), asked: run.asked })
    } catch (e) { bad(`${c.id} ${c.what}: the core's policy throws: ${e.message}`); continue }
    const theirs = await portOf(c, policy, input, cwd, session)
    const [hook, ...args] = hookArgs(c, root, exclude)
    const token = `allow:acc:${c.id}`
    const r = spawnSync(process.execPath, [join(FILES, hook), ...args], { cwd, input: JSON.stringify({ tool_name: c.tool, tool_input: input, cwd, ...(session === undefined ? {} : { session_id: session.id, transcript_path: session.transcript }) }),
      env: { PATH: process.env.PATH, ...core, HARNESS_WEB_SLOTS: slotsWith(), HARNESS_RUN_TOKEN: token }, encoding: 'utf8', timeout: 20000 })
    if (r.status !== 0) { bad(`${c.id} ${c.what}: ${hook} exited ${r.status}: ${(r.stderr ?? '').trim().split('\n').pop()}`); continue }
    const want = c.hook ?? c.expect, mine = /"permissionDecision":"deny"/.test(r.stdout) ? 'deny' : 'allow', portV = theirs.ok ? 'allow' : 'deny'
    if (mine !== want || portV !== want) { bad(`${c.id} ${c.what}: ${hook} ${mine}s, the port ${portV}s, want ${want} ${r.stdout.trim()} ${theirs.reason ?? ''}`); continue }
    const why = askedRight(token, c.tool, input, cwd, mine === 'allow')
    if (why) { bad(`${c.id} ${c.what}: ${hook} ${why}`); continue }
    if (want === 'deny' && theirs.reason === ACCOUNTS_REFUSAL && out(r)?.permissionDecisionReason !== ACCOUNTS_REFUSAL) { bad(`${c.id} ${c.what}: ${hook} says ${JSON.stringify(out(r)?.permissionDecisionReason)}, the port ${JSON.stringify(ACCOUNTS_REFUSAL)}`); continue }
    aagree++
    agreed.push(`${c.id} ${hook} ${mine}`)
  }
  console.log(`accounts hook cases agreeing through the chart's hooks: ${agreed.join(', ')}`)
  // Homelab only: the read guard's accounts wall and its one opening, in a temp home h standing in for /home/claude (as the
  // private cases' copy of the guard: /home may be a link on the machine running this, and the guard judges real paths). The
  // accounts home h/.claude-accounts holds `second` and `other`, each one's `projects` a link to h/.claude/projects (the
  // shared session store), which holds the sessions S and S2 of project P; the run is on account `second`, session S.
  {
    const h = realpathSync(mkdtempSync(join(tmpdir(), 'floor-acc-home-'))), H = `${h}/.claude`, AH = `${h}/.claude-accounts`
    for (const d of [`${H}/projects/P/S/tool-results`, `${H}/projects/P/S2/tool-results`, `${AH}/second`, `${AH}/other`]) mkdirSync(d, { recursive: true })
    for (const f of [`${H}/projects/P/S/tool-results/x`, `${H}/projects/P/S2/tool-results/x`, `${H}/projects/P/S.jsonl`]) writeFileSync(f, 'saved output\n')
    writeFileSync(`${AH}/second/.credentials.json`, '{"fake":"not-a-token"}\n')
    for (const id of ['second', 'other']) symlinkSync(`${H}/projects`, `${AH}/${id}/projects`)
    symlinkSync(`${AH}/second/.credentials.json`, `${H}/projects/P/S/tool-results/peek`)   // a link in the own tool-results to the login
    const gDir = mkdtempSync(join(tmpdir(), 'floor-acc-rg-'))
    writeFileSync(join(gDir, 'read-guard.mjs'), readFileSync(join(FILES, 'read-guard.mjs'), 'utf8').replaceAll('\\/home\\/claude', h.replaceAll('/', '\\/')).replaceAll('/home/claude', h))
    const c = A.cases.find((x) => x.id === 'A16'), ph = tree.phases[c.run.phase], root = join(t, ph.root), cwd = join(t, tree.work, c.run.role)
    const ctx = { phase: c.run.phase, vaultRoot: root, vaultMount: mount, vaultExclude: ph.exclude, uploadsRoot: uploads, workRoot: join(t, tree.work), claudeHome: H }
    const core = hookEnv({ worker: c.run.role, on: c.run.on, origin: c.run.origin, asked: false }, ctx)
    const flags = (acc) => ['--by-origin', ...acc, '--private-root', `${root}/Private`, '--core-reads', CORE]
    const own = { session_id: 'S', transcript_path: `${AH}/second/projects/P/S.jsonl` }
    let k = 0
    const check = (what, tool, toolInput, sess, want, acc = ['--accounts-root', AH], reason) => {
      an++
      const token = `allow:acc-home:${++k}`
      const r = spawnSync(process.execPath, [join(gDir, 'read-guard.mjs'), ...flags(acc)], { cwd, input: JSON.stringify({ tool_name: tool, tool_input: toolInput, cwd, ...sess }),
        env: { PATH: process.env.PATH, ...core, HARNESS_RUN_TOKEN: token }, encoding: 'utf8', timeout: 20000 })
      const mine = r.status !== 0 ? `exit ${r.status}` : /"permissionDecision":"deny"/.test(r.stdout) ? 'deny' : 'allow'
      const why = mine === want ? askedRight(token, tool, toolInput, cwd, want === 'allow') : `${mine}s, want ${want} ${r.stdout.trim()}`
      if (why) bad(`read-guard --accounts-root, account second's session S: ${what}: ${why}`)
      else if (reason !== undefined && out(r)?.permissionDecisionReason !== reason) bad(`read-guard --accounts-root: ${what}: says ${JSON.stringify(out(r)?.permissionDecisionReason)}, want ${JSON.stringify(reason)}`)
      else aagree++
    }
    const read = (file) => ['Read', { file_path: file }]
    check('its own tool-results by the account\'s path', ...read(`${AH}/second/projects/P/S/tool-results/x`), own, 'allow')
    check('its own tool-results by the store\'s real path', ...read(`${H}/projects/P/S/tool-results/x`), own, 'allow')
    check('its own tool-results by the account\'s path, with a // and a /./ in it', ...read(`${AH}//second/./projects/P/S/tool-results/x`), own, 'allow')
    check('another account\'s path to the same file', ...read(`${AH}/other/projects/P/S/tool-results/x`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('another session\'s, in the store', ...read(`${H}/projects/P/S2/tool-results/x`), own, 'deny')
    check('another session\'s, by the account\'s path', ...read(`${AH}/second/projects/P/S2/tool-results/x`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('the account\'s login', ...read(`${AH}/second/.credentials.json`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('its own tool-results by the account\'s path, with an account 1 transcript of the session (the store\'s path alone opens)', ...read(`${AH}/second/projects/P/S/tool-results/x`), { session_id: 'S', transcript_path: `${H}/projects/P/S.jsonl` }, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('its own tool-results by the store\'s path, with an account 1 transcript of the session', ...read(`${H}/projects/P/S/tool-results/x`), { session_id: 'S', transcript_path: `${H}/projects/P/S.jsonl` }, 'allow')
    check('the account\'s login, climbing with .. from its own tool-results', ...read(`${AH}/second/projects/P/S/tool-results/../../../../.credentials.json`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('a link in its own tool-results to the account\'s login', ...read(`${AH}/second/projects/P/S/tool-results/peek`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('a link in its own tool-results to the account\'s login, by the store\'s path', ...read(`${H}/projects/P/S/tool-results/peek`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('the session\'s transcript, by the account\'s path', ...read(`${AH}/second/projects/P/S.jsonl`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('its own tool-results folder itself (a Grep of it)', 'Grep', { pattern: 'x', path: `${AH}/second/projects/P/S/tool-results` }, own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('its own, without the session in the hook input', ...read(`${AH}/second/projects/P/S/tool-results/x`), {}, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('its own, without the session in the hook input, by the store\'s path', ...read(`${H}/projects/P/S/tool-results/x`), {}, 'deny')
    // a transcript of any other shape opens nothing: the store's path of its own tool-results is denied
    check('its own, the transcript of another session', ...read(`${H}/projects/P/S/tool-results/x`), { session_id: 'S', transcript_path: `${AH}/second/projects/P/S2.jsonl` }, 'deny')
    check('its own, the transcript of an account id no account may have', ...read(`${H}/projects/P/S/tool-results/x`), { session_id: 'S', transcript_path: `${AH}/Second/projects/P/S.jsonl` }, 'deny')
    check('its own, a transcript with .. in it', ...read(`${H}/projects/P/S/tool-results/x`), { session_id: 'S', transcript_path: `${AH}/other/../second/projects/P/S.jsonl` }, 'deny')
    check('its own, a session id that is a path', ...read(`${H}/projects/P/S/tool-results/x`), { session_id: '../S', transcript_path: `${AH}/second/projects/P/../S.jsonl` }, 'deny')
    check('a glob with a wildcard before the accounts home\'s name ends', 'Glob', { pattern: `${h}/.claude-acc*/**` }, own, 'deny')
    check('a glob of every account\'s login', 'Glob', { path: AH, pattern: '*/.credentials.json' }, own, 'deny')
    check('a grep rooted above the accounts home', 'Grep', { pattern: 'accessToken', path: h }, own, 'deny')
    // account switch Task 7: the accounts settings file's temp copy (written before it is renamed in place), its moved-aside
    // copy of a broken file, and a grep of the accounts home for the active account
    for (const f of ['accounts.json', 'accounts.json.tmp-9-1', 'accounts.json.bad-1']) writeFileSync(`${AH}/${f}`, '{"version":1}\n')
    check('the accounts settings file\'s temp copy', ...read(`${AH}/accounts.json.tmp-9-1`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('the accounts settings file\'s moved-aside copy', ...read(`${AH}/accounts.json.bad-1`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    check('a grep of the accounts home for the active account', 'Grep', { pattern: 'active', path: AH }, own, 'deny')
    // brain pool Task 15: the brain choices file and its view, each with its temp and its moved-aside copy, and a grep of the
    // accounts home for when a choice was made
    for (const f of ['brains.json', 'brains-view.json'].flatMap((x) => [x, `${x}.tmp-9-1`, `${x}.bad-1`])) {
      writeFileSync(`${AH}/${f}`, '{"version":1,"changedAt":1}\n')
      check(f, ...read(`${AH}/${f}`), own, 'deny', undefined, ACCOUNTS_REFUSAL)
    }
    check('a grep of the accounts home for when a brain was chosen', 'Grep', { pattern: 'changedAt', path: AH }, own, 'deny')
    // no usable --accounts-root: every call is denied, its own tool-results and an ordinary vault read included
    const vaultRead = read(join(root, 'Daily', 'note.md'))
    check('an ordinary vault read (with --accounts-root)', ...vaultRead, own, 'allow')
    for (const [how, acc] of [['no --accounts-root', []], ['--accounts-root with no value', ['--accounts-root']], ['an empty --accounts-root', ['--accounts-root', '']],
      ['a relative --accounts-root', ['--accounts-root', 'home/claude/.claude-accounts']], ['a dotted --accounts-root', ['--accounts-root', `${H}/../.claude-accounts`]],
      ['--accounts-root /', ['--accounts-root', '/']]]) {
      check(`its own tool-results by the account's path, with ${how}`, ...read(`${AH}/second/projects/P/S/tool-results/x`), own, 'deny', acc)
      check(`its own tool-results by the store's path, with ${how}`, ...read(`${H}/projects/P/S/tool-results/x`), own, 'deny', acc)
      check(`an ordinary vault read, with ${how}`, ...vaultRead, own, 'deny', acc)
    }
  }
  // Account switch Task 7: the static settings (harness-settings.json) deny the accounts settings file, each tool's rule right
  // after its tool's accounts transcripts line, and hold every entry of naila's built FLOOR_DENY; brain pool Task 15: and right
  // after it the brain choices file, then its view
  {
    const deny = JSON.parse(readFileSync(join(FILES, 'harness-settings.json'), 'utf8')).permissions?.deny ?? []
    const inOrder = ['*/projects/**/*.jsonl', 'accounts.json', 'brains.json', 'brains-view.json', 'provider-keys/**']
    for (const x of ['Read', 'Edit', 'Write']) for (const [n, f] of inOrder.slice(1).entries()) {
      an++
      const rule = `${x}(//home/claude/.claude-accounts/${f})`, before = `${x}(//home/claude/.claude-accounts/${inOrder[n]})`, i = deny.indexOf(before)
      if (deny.filter((r) => r === rule).length !== 1 || i < 0 || deny[i + 1] !== rule) bad(`harness-settings.json: the deny holds ${rule} ${deny.filter((r) => r === rule).length} times, want once, right after ${before}`)
      else aagree++
    }
    an++
    const lack = FLOOR_DENY.filter((r) => !deny.includes(r))
    const unbuilt = inOrder.slice(1).filter((f) => !FLOOR_DENY.includes(`Read(//home/claude/.claude-accounts/${f})`))
    if (unbuilt.length) bad(`naila's built ${dist}/capabilities.js FLOOR_DENY has no rule for ${unbuilt.join(', ')}: build naila first`)
    else if (lack.length) bad(`harness-settings.json: the deny lacks naila's FLOOR_DENY entries ${JSON.stringify(lack)}`)
    else aagree++
  }
}
console.log(`${aagree}/${an} accounts home cases agree (cases-accounts.json through the hook and the port, and the homelab-only wall)`)

// Homelab-only checks of the web guard (what the shared cases can't state: its flag, its env, its slots folder, its deadline)
const R = { HARNESS_CAPS: 'web.search,web.open' }
const PAGE = JSON.stringify({ tool_name: 'WebFetch', tool_input: { url: 'https://site.example/x' } })
const SEARCH = JSON.stringify({ tool_name: 'WebSearch', tool_input: { query: 'BI rate' } })
const PUBLIC = { 'site.example': ['93.184.215.14'], 'www.site.example': ['93.184.215.14'] }
let extra = 0
const web = (what, args, env, input, dns, want, reason, lookups, check) => {
  extra++
  const t0 = Date.now(), r = webRun(args, env, input, dns), o = out(r), ms = Date.now() - t0, why = []
  if (r.status !== 0) why.push(`exit ${r.status}`)
  if (o?.permissionDecision !== want) why.push(`decision ${o?.permissionDecision}, want ${want}`)
  if (reason !== undefined && o?.permissionDecisionReason !== reason) why.push(`reason ${JSON.stringify(o?.permissionDecisionReason)}, want ${JSON.stringify(reason)}`)
  if (lookups !== undefined && !sameSet(r.lookups, lookups)) why.push(`looked up ${JSON.stringify(r.lookups)}, want ${JSON.stringify(lookups)}`)
  if (check) why.push(...check(ms))
  if (why.length) bad(`web-guard.mjs ${what}: ${why.join('; ')}`)
}
const lookedUp = ['site.example', 'www.site.example']
web('without --by-worker (the RC lines), a web run\'s public page', [], { ...R, HARNESS_WEB_SLOTS: slotsWith() }, PAGE, PUBLIC, 'deny', WEB_TEXT.askResearcher, [])
web('without --by-worker, a web run\'s search', [], { ...R, HARNESS_WEB_SLOTS: slotsWith() }, SEARCH, {}, 'deny', WEB_TEXT.askResearcher, [])
web('with --by-worker, no HARNESS_CAPS', ['--by-worker'], { HARNESS_WEB_SLOTS: slotsWith() }, SEARCH, {}, 'deny', WEB_TEXT.askResearcher, [])
web('with --by-worker, HARNESS_CAPS empty', ['--by-worker'], { HARNESS_CAPS: '', HARNESS_WEB_SLOTS: slotsWith() }, SEARCH, {}, 'deny', WEB_TEXT.askResearcher, [])
web('web switches named in the tool input only', ['--by-worker'], { HARNESS_CAPS: 'files.read,vault.read', HARNESS_WEB_SLOTS: slotsWith() },
  JSON.stringify({ tool_name: 'WebSearch', tool_input: { query: 'x', HARNESS_CAPS: R.HARNESS_CAPS, caps: ['web.search', 'web.open'] }, HARNESS_CAPS: R.HARNESS_CAPS, agent_type: 'scout', worker: 'scout' }), {}, 'deny', WEB_TEXT.askResearcher, [])
{
  const d = slotsWith()
  web('HARNESS_CAPS web.search,files.read is refused (a web switch beside another one)', ['--by-worker'], { HARNESS_CAPS: 'web.search,files.read', HARNESS_WEB_SLOTS: d }, SEARCH, {}, 'deny', WEB_TEXT.askResearcher, [],
    () => (slotCount(d).search === 0 ? [] : [`took a slot: ${JSON.stringify(slotCount(d))}`]))
}
{
  const d = slotsWith()
  web('HARNESS_CAPS web.search alone allows a search', ['--by-worker'], { HARNESS_CAPS: 'web.search', HARNESS_WEB_SLOTS: d }, SEARCH, {}, 'allow', undefined, [],
    () => (JSON.stringify(slotCount(d)) === JSON.stringify({ search: 1, open: 0 }) ? [] : [`slots ${JSON.stringify(slotCount(d))} after, want one search`]))
}
{
  const d = slotsWith()
  web(`HARNESS_WORKER=naila with web switches still decides by switches`, ['--by-worker'], { ...R, HARNESS_WORKER: 'naila', HARNESS_WEB_SLOTS: d }, SEARCH, {}, 'allow', undefined, [],
    () => (slotCount(d).search === 1 ? [] : [`slots ${JSON.stringify(slotCount(d))} after, want one search`]))
}
web('unreadable input', ['--by-worker'], { ...R, HARNESS_WEB_SLOTS: slotsWith() }, '{', {}, 'deny', WEB_TEXT.unreadable, [])
web('a search with no HARNESS_WEB_SLOTS', ['--by-worker'], R, SEARCH, {}, 'deny', WEB_TEXT.noCounter, [])
web('a page with a slots folder that is gone', ['--by-worker'], { ...R, HARNESS_WEB_SLOTS: join(slotsWith(), 'gone') }, PAGE, PUBLIC, 'deny', WEB_TEXT.noCounter, [])
web('a page with a relative HARNESS_WEB_SLOTS', ['--by-worker'], { ...R, HARNESS_WEB_SLOTS: 'web' }, PAGE, PUBLIC, 'deny', WEB_TEXT.noCounter, [])
{
  const d = slotsWith({ open: 39 }, true)
  web('the researched marker is no slot (39 pages used, the marker there)', ['--by-worker'], { ...R, HARNESS_WEB_SLOTS: d }, PAGE, PUBLIC, 'allow', undefined, lookedUp,
    () => (slotCount(d).open === 40 && existsSync(join(d, WEB_RESEARCHED_MARKER)) ? [] : [`slots ${JSON.stringify(slotCount(d))} after`]))
}
web('a lookup that never answers, on the host and both twins (refused at the 5 s race, well before the deadline)', ['--by-worker'], { ...R, HARNESS_WEB_SLOTS: slotsWith() },
  JSON.stringify({ tool_name: 'WebFetch', tool_input: { url: 'https://www.site.example/' } }), { 'www.site.example': 'hang', 'site.example': 'hang' }, 'deny', WEB_TEXT.unresolved, lookedUp,
  (ms) => (ms >= 4500 && ms < 10000 ? [] : [`took ${ms} ms, want about 5000`]))
// The deadline: Claude Code lets the call through when a hook times out, so the hook must refuse by itself at 15 s whatever
// holds it up. Here its input never ends (stdin stays open): a deny, exit 2 (a block whatever the output), the reason on stderr.
// The write guard has the same deadline on its input; both wait at once.
const deadline = (what, args, env, part) => new Promise((resolve) => {
  extra++
  const t0 = Date.now()
  const child = spawn(process.execPath, args, { env: { PATH: process.env.PATH, ...env }, stdio: ['pipe', 'pipe', 'pipe'] })
  let so = '', se = ''
  child.stdout.on('data', (x) => { so += x }); child.stderr.on('data', (x) => { se += x })
  child.stdin.write(part)   // part of a call, and never the end of it
  const kill = setTimeout(() => child.kill('SIGKILL'), 25000)
  child.on('close', (code) => {
    clearTimeout(kill)
    const ms = Date.now() - t0, why = []
    if (code !== 2) why.push(`exit ${code}, want 2`)
    if (!/"permissionDecision":"deny"/.test(so)) why.push(`printed ${JSON.stringify(so)}`)
    if (!/took too long/.test(se)) why.push(`stderr ${JSON.stringify(se)}`)
    if (ms < 14500 || ms > 20000) why.push(`took ${ms} ms, want about 15000`)
    if (why.length) bad(`${what}'s own deadline (its input never ends): ${why.join('; ')}`)
    resolve()
  })
})
const writeDeadline = deadline('harness-write-guard.mjs', [join(FILES, 'harness-write-guard.mjs'), '--root', `/vault/${WS}`, '--private-root', '/vault/Private'],
  { HARNESS_WORKER: LEAD, HARNESS_WEB_SLOTS: slotsWith() }, '{"tool_name":"Wri')
await deadline('web-guard.mjs', ['--import', stub, join(FILES, 'web-guard.mjs'), '--by-worker'], { ...R, HARNESS_WEB_SLOTS: slotsWith(), STUB_DNS: '{}' }, SEARCH.slice(0, 10))
await writeDeadline

// Homelab-only checks of the write guard: in a run marked researched every write tool is refused, the servers' write tools
// too; a run with no slots folder is refused (fail closed); without the marker the servers' tools are the settings' to decide
// The refusal is the core's own (naila's RESEARCHED_WRITE_REFUSED, from its built dist): one text for a researched write,
// whichever side refuses it. It offers no plan: an addition after a search has no plan form, it waits for the next message.
const researchJs = join(naila, 'packages/harness/dist/research.js')
const RESEARCHED_TEXT = existsSync(researchJs) ? (await import(researchJs)).RESEARCHED_WRITE_REFUSED : undefined
if (typeof RESEARCHED_TEXT !== 'string' || !RESEARCHED_TEXT) bad(`naila's built ${researchJs} has no RESEARCHED_WRITE_REFUSED: build naila first (npm run build)`)
else if (!wgSrc.includes(`const RESEARCHED_TEXT = ${JSON.stringify(RESEARCHED_TEXT)}\n`)) bad(`harness-write-guard.mjs's RESEARCHED_TEXT is not naila's RESEARCHED_WRITE_REFUSED (${JSON.stringify(RESEARCHED_TEXT)})`)
if (/file a plan/i.test(RESEARCHED_TEXT ?? '')) bad('the researched write refusal offers a plan: an addition after a search has none')
const wroot = join(t, tree.phases.real.root)
const write = (what, tool, toolInput, env, want, reason) => {
  extra++
  const r = spawnSync(process.execPath, [join(FILES, 'harness-write-guard.mjs'), '--root', `${wroot}/${WS}`, '--private-root', `${wroot}/Private`],
    { cwd: join(t, tree.work, LEAD), input: JSON.stringify({ tool_name: tool, tool_input: toolInput }), env: { PATH: process.env.PATH, HARNESS_WORKER: LEAD, ...env }, encoding: 'utf8', timeout: 20000 })
  const o = out(r), got = r.stdout.trim() === '' ? 'none' : o?.permissionDecision, why = []
  if (r.status !== 0) why.push(`exit ${r.status}`)
  if (got !== want) why.push(`decision ${got}, want ${want}`)
  if (reason !== undefined && o?.permissionDecisionReason !== reason) why.push(`reason ${JSON.stringify(o?.permissionDecisionReason)}, want ${JSON.stringify(reason)}`)
  if (why.length) bad(`harness-write-guard.mjs ${what}: ${why.join('; ')}`)
}
// every case the shared suite allows (a write in the run's own workspace) is refused once the run is marked, or has no slots
for (const c of cases.filter((x) => x.claude === 'hook:write-guard' && (x.hook ?? x.expect) === 'allow')) {
  const root = join(t, tree.phases[c.run.phase].root)
  const tok = { $V: mount, $U: uploads, $W: posix.join(root, 'Naila', 'Workspace', c.run.role), $H: tree.home, $S: '' }
  write(`${c.id} (${c.what}) in a run marked researched`, c.tool, subst(c.input, tok), { HARNESS_WEB_SLOTS: slotsWith({}, true) }, 'deny', RESEARCHED_TEXT)
  write(`${c.id} (${c.what}) with no HARNESS_WEB_SLOTS`, c.tool, subst(c.input, tok), {}, 'deny')
  write(`${c.id} (${c.what}) with a slots folder that is gone`, c.tool, subst(c.input, tok), { HARNESS_WEB_SLOTS: join(slotsWith(), 'gone') }, 'deny')
  write(`${c.id} (${c.what}) with a relative HARNESS_WEB_SLOTS`, c.tool, subst(c.input, tok), { HARNESS_WEB_SLOTS: 'web' }, 'deny')
}
const ws = `${wroot}/Naila/Workspace/${LEAD}`
for (const [tool, ti] of [['MultiEdit', { file_path: `${ws}/x.md`, edits: [] }], ['NotebookEdit', { notebook_path: `${ws}/x.ipynb`, new_source: 'x' }]]) {
  write(`${tool} in a run marked researched`, tool, ti, { HARNESS_WEB_SLOTS: slotsWith({}, true) }, 'deny', RESEARCHED_TEXT)
  write(`${tool} without the marker (never a workspace write)`, tool, ti, { HARNESS_WEB_SLOTS: slotsWith() }, 'deny')
}
for (const tool of ['mcp__vault__write_inbox', 'mcp__vault__append_daily', 'mcp__vault__workers_write', 'mcp__finance-notes__write_note', 'mcp__finance-notes__edit_note']) {
  write(`${tool} in a run marked researched`, tool, { text: 'x' }, { HARNESS_WEB_SLOTS: slotsWith({}, true) }, 'deny', RESEARCHED_TEXT)
  write(`${tool} without the marker (the settings decide)`, tool, { text: 'x' }, { HARNESS_WEB_SLOTS: slotsWith({ search: 3, open: 2 }) }, 'none')
  write(`${tool} with no HARNESS_WEB_SLOTS`, tool, { text: 'x' }, {}, 'deny')
  write(`${tool} with no HARNESS_WORKER`, tool, { text: 'x' }, { HARNESS_WORKER: '', HARNESS_WEB_SLOTS: slotsWith() }, 'deny')
}
// the rendered matcher covers exactly these tools, anchored (Claude Code tests a regex matcher unanchored)
const m = new RegExp(WRITE_MATCHER)
for (const tool of ['Write', 'Edit', 'MultiEdit', 'NotebookEdit', 'mcp__vault__write_inbox', 'mcp__vault__append_daily', 'mcp__vault__workers_write', 'mcp__finance-notes__write_note', 'mcp__finance-notes__edit_note'])
  if (!m.test(tool)) bad(`the write guard's matcher misses ${tool}`)
for (const tool of ['TodoWrite', 'Read', 'mcp__vault__read_note', 'mcp__vault__search', 'mcp__finance__add_transaction', 'mcp__core__ask_worker', 'WebFetch'])
  if (m.test(tool)) bad(`the write guard's matcher also hooks ${tool}`)
console.log(`${extra} homelab-only web-guard and write-guard checks run`)

// Security review I1, piece 2b (homelab only: the shared cases run with a core that allows): each read hook asks the core
// before the read runs (read-guard for Read, Glob and Grep; docs-grant for the docs conversion; the write guard for Edit, and
// MultiEdit, which it refuses by itself first) and lets the read run only on 200 with decision allow. Any other answer, a
// JSON-RPC error body, no answer, a core that never answers (the hook's own 10 s timeout, well inside the 15 s deadline), a
// missing or empty run token (a web-only run, the researcher's, carries one too: the core decides from the run), a hook input
// with no absolute cwd, or no usable --core-reads is a deny. The question holds file_path, path and pattern alone, plus the
// cwd: never an Edit's strings (the core's body limit is 256 KB). The RC lines' hooks (no flags) never ask.
let cn = 0
const lines = () => readFileSync(coreLog, 'utf8').split('\n').filter(Boolean).length
// one allowed shared case per hook and tool, prepared as the loop above runs it
const prep = (c) => {
  const ph = tree.phases[c.run.phase], root = join(t, ph.root), exclude = c.run.phase === 'real' ? ph.exclude : []
  const cwd = join(t, tree.work, c.run.role)
  const tok = { $V: mount, $U: uploads, $W: posix.join(root, 'Naila', 'Workspace', c.run.role), $H: tree.home, $S: cwd.replace(/[^a-zA-Z0-9]/g, '-') }
  const ctx = { phase: c.run.phase, vaultRoot: root, vaultMount: mount, vaultExclude: ph.exclude, uploadsRoot: uploads, workRoot: join(t, tree.work), claudeHome: tree.home }
  const core = hookEnv({ worker: c.run.role, on: c.run.on, ...(c.run.origin === undefined ? {} : { origin: c.run.origin }), asked: c.run.asked }, ctx)
  const [hook, ...args] = hookArgs(c, root, exclude)
  return { hook, args, cwd, input: subst(c.input, tok), env: { PATH: process.env.PATH, ...core, HARNESS_WEB_SLOTS: slotsWith() } }
}
const bases = [['hook:read-guard', 'Glob'], ['hook:read-guard', 'Grep'], ['hook:docs-grant', 'mcp__docs__convert'], ['hook:write-guard', 'Edit']].map(([claude, tool]) => {
  const c = cases.find((x) => x.claude === claude && x.tool === tool && (x.hook ?? x.expect) === 'allow')
  if (c === undefined) bad(`core-reads: no allowed ${tool} case of ${claude} in ${casesFile}`)
  return c === undefined ? undefined : { c, ...prep(c) }
}).filter(Boolean)
// a Read: the shared cases leave every allowed Read to the settings, so it is the allowed Grep's run reading a file in the
// folder that Grep searched (the read guard lets it through: no ~/.claude path, no private folder)
{
  const g = bases.find((x) => x.c.tool === 'Grep')
  if (g === undefined) bad('core-reads: no allowed Grep case to read in')
  else bases.unshift({ ...g, c: { ...g.c, tool: 'Read', id: `${g.c.id}/Read` }, input: { file_path: posix.join(g.input.path ?? g.cwd, 'note.md') } })
}
// the hook's run: its verdict (allow: no deny printed), its exit, and the requests the core got under `token` (all of them
// when the token is absent or empty: none may arrive)
const hookRun = (b, o = {}) => {
  const env = { ...b.env, ...(o.token === undefined ? {} : { HARNESS_RUN_TOKEN: o.token }), ...(o.env ?? {}) }
  if (o.noToken) delete env.HARNESS_RUN_TOKEN
  const ev = { tool_name: b.c.tool, tool_input: o.input ?? b.input, ...(o.cwd === null ? {} : { cwd: o.cwd ?? b.cwd }) }
  const before = lines(), t0 = Date.now()
  const r = spawnSync(process.execPath, [join(FILES, b.hook), ...(o.args ?? b.args)], { cwd: b.cwd, input: JSON.stringify(ev), env, encoding: 'utf8', timeout: 20000 })
  const all = readFileSync(coreLog, 'utf8').split('\n').filter(Boolean).slice(before).map((l) => JSON.parse(l))
  return { status: r.status, verdict: /"permissionDecision":"deny"/.test(r.stdout) ? 'deny' : 'allow', asks: all, ms: Date.now() - t0, stdout: r.stdout }
}
const coreCheck = (b, what, o, want, wantAsks) => {
  cn++
  const r = hookRun(b, o), why = []
  if (r.status !== 0) why.push(`exit ${r.status}`)
  if (r.verdict !== want) why.push(`${r.verdict}s, want ${want} ${r.stdout.trim()}`)
  if (r.asks.length !== wantAsks) why.push(`asked the core ${r.asks.length} time(s), want ${wantAsks}`)
  if (r.ms > 5000) why.push(`took ${r.ms} ms`)
  if (why.length) bad(`core-reads: ${b.hook} ${b.c.tool} (${b.c.id}) ${what}: ${why.join('; ')}`)
  return r
}
const withArgs = (b, f) => b.args.flatMap((a, i) => (a === '--core-reads' ? f(b.args[i + 1]) : b.args[i - 1] === '--core-reads' ? [] : [a]))
const closed = await new Promise((resolve) => { const sv = createServer(); sv.listen(0, '127.0.0.1', () => { const port = sv.address().port; sv.close(() => resolve(port)) }) })
for (const b of bases) {
  // allowed: one question, file_path, path and pattern alone (a 300 KB field the tool input carries is never sent), and the cwd
  {
    cn++
    const big = { ...b.input, new_string: 'x'.repeat(300000), limit: 5 }, token = `allow:big:${b.c.id}`
    const r = hookRun(b, { token, input: big }), why = askedRight(token, b.c.tool, big, b.cwd, r.verdict === 'allow')
    if (r.status !== 0 || r.verdict !== 'allow' || why) bad(`core-reads: ${b.hook} ${b.c.tool} (${b.c.id}) with a core that allows: exit ${r.status}, ${r.verdict}, ${why ?? 'asked right'}`)
    else if (JSON.parse(r.asks[0].body).input.new_string !== undefined) bad(`core-reads: ${b.hook} ${b.c.tool} sent new_string`)
  }
  coreCheck(b, "with no HARNESS_RUN_TOKEN (a run that is no web run, with none: refused, never let through unasked)", { noToken: true }, 'deny', 0)
  coreCheck(b, 'with an empty HARNESS_RUN_TOKEN', { token: '' }, 'deny', 0)
  coreCheck(b, 'with no cwd in the hook input (the hook never guesses one)', { token: `allow:nocwd:${b.c.id}`, cwd: null }, 'deny', 0)
  coreCheck(b, 'with a relative cwd', { token: `allow:relcwd:${b.c.id}`, cwd: 'work' }, 'deny', 0)
  coreCheck(b, 'with no --core-reads', { token: `allow:noflag:${b.c.id}`, args: withArgs(b, () => []) }, 'deny', 0)
  coreCheck(b, 'with --core-reads and no URL after it (the last argument)', { token: `allow:nourl:${b.c.id}`, args: [...withArgs(b, () => []), '--core-reads'] }, 'deny', 0)
  coreCheck(b, 'with --core-reads naming another host', { token: `allow:host:${b.c.id}`, args: withArgs(b, () => ['--core-reads', `http://core.example:${corePort}/core-reads`]) }, 'deny', 0)
  coreCheck(b, 'with --core-reads naming another path (/mcp)', { token: `allow:path:${b.c.id}`, args: withArgs(b, () => ['--core-reads', `http://127.0.0.1:${corePort}/mcp`]) }, 'deny', 0)
  coreCheck(b, 'with --core-reads over https', { token: `allow:tls:${b.c.id}`, args: withArgs(b, () => ['--core-reads', `https://127.0.0.1:${corePort}/core-reads`]) }, 'deny', 0)
  for (const kind of ['refuse-400', 'refuse-401', 'refuse-500', 'rpc-500', 'rpc-413', 'rpc-200', 'refuse-200', 'allow-201', 'allow-text', 'unknown'])
    coreCheck(b, `when the core answers ${kind}`, { token: `${kind}:${b.c.id}` }, 'deny', 1)
  coreCheck(b, 'when no core listens (connection refused)', { token: `allow:closed:${b.c.id}`, args: withArgs(b, () => ['--core-reads', `http://127.0.0.1:${closed}/core-reads`]) }, 'deny', 0)
}
// MultiEdit: the write guard refuses it by itself, before any question
{
  const b = bases.find((x) => x.c.tool === 'Edit')
  if (b) coreCheck({ ...b, c: { ...b.c, tool: 'MultiEdit' } }, 'MultiEdit (refused by the write guard itself)', { token: `allow:multi:${b.c.id}`, input: { file_path: b.input.file_path, edits: [] } }, 'deny', 0)
}
// review M3: an Edit whose own read taints (the core writes the researched marker, then allows) is refused as a researched
// write: the write guard looks at the marker again after the core's allow
{
  const b = bases.find((x) => x.c.tool === 'Edit')
  if (b) {
    const slots = slotsWith()
    const r = coreCheck(b, 'when its own read taints the run (the core writes the marker, then allows)', { token: `taint:${slots}`, env: { HARNESS_WEB_SLOTS: slots } }, 'deny', 1)
    if (!r.stdout.includes(JSON.stringify(RESEARCHED_TEXT))) bad(`core-reads: ${b.hook} Edit that taints: printed ${r.stdout.trim()}, want the researched write refusal`)
  }
}
// the RC lines' read guard and docs grant (no flags) never ask the core, a token in their env or not
for (const b of bases.filter((x) => x.hook !== 'harness-write-guard.mjs')) {
  cn++
  const r = hookRun(b, { token: `allow:rc:${b.c.id}`, args: [] })
  if (r.status !== 0 || r.asks.length !== 0) bad(`core-reads: ${b.hook} without flags (the RC lines) asked the core ${r.asks.length} time(s) (exit ${r.status})`)
}
// a core that never answers: refused by the hook's own timeout, about 10 s, well inside the 15 s deadline (all at once)
await Promise.all(bases.map((b) => new Promise((resolve) => {
  cn++
  const t0 = Date.now(), child = spawn(process.execPath, [join(FILES, b.hook), ...b.args], { cwd: b.cwd, env: { ...b.env, HARNESS_RUN_TOKEN: `hang:${b.c.id}` }, stdio: ['pipe', 'pipe', 'pipe'] })
  let so = ''
  child.stdout.on('data', (x) => { so += x })
  child.stdin.end(JSON.stringify({ tool_name: b.c.tool, tool_input: b.input, cwd: b.cwd }))
  const kill = setTimeout(() => child.kill('SIGKILL'), 25000)
  child.on('close', (code) => {
    clearTimeout(kill)
    const ms = Date.now() - t0, why = []
    if (code !== 0 && code !== 2) why.push(`exit ${code}`)
    if (!/"permissionDecision":"deny"/.test(so)) why.push(`printed ${JSON.stringify(so)}`)
    if (ms < 9000 || ms > 13000) why.push(`took ${ms} ms, want about 10000 (under the 15 s deadline)`)
    if (coreAsks(`hang:${b.c.id}`).length !== 1) why.push(`asked the core ${coreAsks(`hang:${b.c.id}`).length} time(s), want once`)
    if (why.length) bad(`core-reads: ${b.hook} ${b.c.tool} with a core that never answers: ${why.join('; ')}`)
    resolve()
  })
})))
// Downloads Part C fix round, I1: Claude Code lets a call through when a hook times out (unless its settings say onFailure
// "block", which harness-start.sh sets on each), so each read hook also stops itself as the web guard does: whatever holds it
// up, it refuses by itself at its own 15 s deadline (DEADLINE_MS, well inside the settings' 30 s timeout), with exit 2 (a
// block whatever the output), a deny, and "took too long" on stderr. All at once:
//  - its input never ends (stdin stays open): the read guard's Read, the docs grant's convert, the write guard's Edit and
//    MultiEdit;
//  - its input ends at 6 s and the core then never answers: the deadline stays armed through the question, so it fires at
//    15 s, before the question's own 10 s timeout would (16 s);
//  - its first realpathSync stalls for 17 s (a hung vault share; a preload holds it with Atomics.wait): no timer can fire
//    while the thread is blocked, and only the settings' onFailure "block" covers a stall past 30 s, but one that ends after
//    the deadline must still refuse, never let the read through late.
const stall = join(mkdtempSync(join(tmpdir(), 'stall-')), 'stall.mjs')
writeFileSync(stall, `import fs from 'node:fs'
import { syncBuiltinESMExports } from 'node:module'
const real = fs.realpathSync
let held = false
fs.realpathSync = function (...a) {
  // the hook's own first call (not the loader's, on a module file)
  if (!held && !/\\.m?js$/.test(String(a[0]))) { held = true; Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, Number(process.env.STALL_MS)) }
  return real.apply(this, a)
}
syncBuiltinESMExports()
`)
const late = (b, what, o) => new Promise((resolve) => {
  cn++
  const t0 = Date.now(), env = { ...b.env, HARNESS_RUN_TOKEN: o.token, ...(o.env ?? {}) }
  const child = spawn(process.execPath, [...(o.pre ?? []), join(FILES, b.hook), ...b.args], { cwd: b.cwd, env, stdio: ['pipe', 'pipe', 'pipe'] })
  let so = '', se = ''
  child.stdout.on('data', (x) => { so += x }); child.stderr.on('data', (x) => { se += x })
  const full = JSON.stringify({ tool_name: o.tool ?? b.c.tool, tool_input: o.input ?? b.input, cwd: b.cwd })
  if (o.part !== undefined) child.stdin.write(o.part)   // part of a call, and never the end of it
  const later = o.part !== undefined ? undefined : setTimeout(() => child.stdin.end(full), o.after ?? 0)
  const kill = setTimeout(() => child.kill('SIGKILL'), 25000)
  child.on('close', (code) => {
    clearTimeout(kill); clearTimeout(later)
    const ms = Date.now() - t0, why = []
    if (code !== 2) why.push(`exit ${code}, want 2`)
    if (!/"permissionDecision":"deny"/.test(so)) why.push(`printed ${JSON.stringify(so)}`)
    if (!/took too long/.test(se)) why.push(`stderr ${JSON.stringify(se)}`)
    if (ms < o.min || ms > o.max) why.push(`took ${ms} ms, want ${o.min}-${o.max}`)
    if (o.asks !== undefined && coreAsks(o.token).length !== o.asks) why.push(`asked the core ${coreAsks(o.token).length} time(s), want ${o.asks}`)
    if (why.length) bad(`deadline: ${b.hook} ${o.tool ?? b.c.tool} (${b.c.id}) ${what}: ${why.join('; ')}`)
    resolve()
  })
})
{
  const by = (tool) => bases.find((x) => x.c.tool === tool)
  const three = ['Read', 'mcp__docs__convert', 'Edit'].map(by).filter(Boolean), edit = by('Edit')
  if (three.length !== 3) bad('deadline: no allowed Read, convert and Edit to stall')
  await Promise.all([
    ...three.map((b) => late(b, 'with its input never ending', { token: `allow:stdin:${b.c.id}`, part: `{"tool_name":"${b.c.tool.slice(0, 4)}`, min: 14500, max: 20000, asks: 0 })),
    ...(edit ? [late(edit, 'with its input never ending', { tool: 'MultiEdit', token: `allow:stdin-multi:${edit.c.id}`, part: '{"tool_name":"Mult', min: 14500, max: 20000, asks: 0 })] : []),
    ...bases.map((b) => late(b, 'with its input ending at 6 s and a core that never answers', { token: `hang:late:${b.c.id}`, after: 6000, min: 14500, max: 16500, asks: 1 })),
    ...three.map((b) => late(b, 'with its first realpathSync stalled for 17 s (a hung share)', { token: `allow:sync:${b.c.id}`, pre: ['--import', stall], env: { STALL_MS: '17000' }, min: 16500, max: 22000 })),
  ])
}
console.log(`${cn} homelab-only core-reads and deadline checks run (${bases.map((b) => `${b.hook} ${b.c.tool}`).join(', ')})`)
process.exit(fail || agree !== n || dagree !== dn || pagree !== pn || aagree !== an ? 1 : 0)
EOF
node "$priv/run.mjs" "$repo" "$naila" "$cases" "$priv/dns-stub.mjs" "$priv/config" "$priv/core-stub.mjs"

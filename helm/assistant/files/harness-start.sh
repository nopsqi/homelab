# assistant-harness pod, `harness` container: prepares the runs' Claude Code config from /config, then runs the harness
# core (packages/harness) as the container's main process. Everything it writes is rebuilt on every start.
#   HARNESS_PHASE=test: the test budget (assistant-finance-test, its bearers) and /vault/<test folder>, the only vault folder
#                       this pod mounts in the test phase.
#   HARNESS_PHASE=real: the real budget (assistant-finance) and the whole vault at /vault, except /vault/<test folder>
#                       (VAULT_EXCLUDE: denied to the file tools, left out by the vault servers).
# The test folder, the finance folder and the workspace root are the profile's (/config/harness-setup.json, read through the
# image's setup.js below): Harness-test, Finance and Naila/Workspace in production.
# The runs' CLAUDE_CONFIG_DIR is ~/.claude itself: the login page (the login sidecar, naila.nopsqi.dev/harness) logs in
# there, and a run that renews the token writes it back to the same file, so the pod has one login. Under ~/.claude only
# uploads/<the run's origin channel>/ and its own session's tool-results/ are open to the runs (read-guard.mjs --by-origin, Ruling 16): the
# login, the agent files with the bearers, harness.db (HARNESS_HOME) and other channels' uploads are not. Only the core keeps the write credentials
# (the image's WRITE_CREDENTIALS: the finance write bearer); the workers get the read-only one.
set -eu
export NPM_CONFIG_PREFIX=$HOME/.npm-global PATH=$HOME/.npm-global/bin:$PATH
C=$HOME/.claude
MAIN=/naila/packages/harness/dist/main.js
PREPARE=/naila/packages/harness/dist/providers/claude-code/prepare.js
die() { echo "harness-start: $*" >&2; exit 2; }
case "${HARNESS_PHASE:-}" in test|real) ;; *) die "HARNESS_PHASE must be test or real, got '${HARNESS_PHASE:-}'" ;; esac
[ -f "$MAIN" ] || die "$MAIN is missing: this naila image predates harness mode"
# The worker spec (chart) and the claude-code adapter that writes the agent files from it (image) come together: roll back both.
[ -f "$PREPARE" ] || die "$PREPARE is missing: this naila image predates the worker spec"
[ -f /config/harness-workers.json ] || die "/config/harness-workers.json is missing: this chart predates the worker spec"
# The roles config (harness-workers.json version 6, workers by plan: the planned restart's settings, restart, and the texts'
# limit, texts, beside plan 7b's summary trigger; since pure-core phase 5 every role permanent or temporary, a temporary one
# hired by the lead for one job and released, `hireable` on a temporary role) and the image that reads it come together. An
# image without workers-spec.js, or whose ROLES_SPEC_VERSION is below 6 or no number, predates the chart (the import error
# printed first): it would refuse the spec at start, or misread it. One whose ROLES_SPEC_VERSION is above 6 is newer than the
# chart, and says so (the image refuses an older chart's spec in turn, naming the chart). Each fails the start. The roles'
# instructions files are the spec's to name: prepare.js refuses one that is missing.
SPEC_JS=/naila/packages/harness/dist/workers-spec.js
node -e '
const fail = (m) => { console.error(`harness-start: ${m}`); process.exit(2) }
const old = "this naila image predates workers by plan (roles spec 6): deploy the image that ships with this chart, or roll both back (revert the promote merge)"
import(process.argv[1]).then((m) => {
if (m.ROLES_SPEC_VERSION === 6) return
const v = m.ROLES_SPEC_VERSION
if (Number.isInteger(v) && v > 6) fail(`this naila image is newer than this chart (roles spec ${v}): deploy the chart that ships with it`)
fail(old)
}, (e) => fail(`cannot load ${process.argv[1]}: ${e?.message ?? e}: ${old}`))' "$SPEC_JS"
# PAIRING: the image's services
# Pure-core phase 3 (services as plug-ins): the services this chart enables (HARNESS_SERVICES: {"version":1,"services":{"<id>":
# {"writeCredentials":[…]}}}) and the image that declares them (dist/services/registry.js) come together. An image without
# the registry, or whose SERVICES_SPEC_VERSION is not 1, predates the chart; a service the image doesn't declare, or one whose
# write credentials differ from the image's (exactly, [] included), means the two were not shipped together. Either fails the
# start (the import error printed first). The later checks take the bearers, the leak check's credentials and the write
# guard's tools from the same registry.
SERVICES_JS=/naila/packages/harness/dist/services/registry.js
node -e '
const util = require("util"), [file] = process.argv.slice(1)
const fail = (m) => { console.error(`harness-start: ${m}`); process.exit(2) }
const old = "this naila image predates pure-core phase 3 (services as plug-ins): deploy the image that ships with this chart, or roll both back (revert the promote merge)"
const differ = "HARNESS_SERVICES and the image\x27s services differ: ship them together"
const broken = "this naila image\x27s registry is inconsistent"
const NAME = /^[A-Z][A-Z0-9_]*$/
;(async () => {
let img
try { img = await import(file) } catch (e) { fail(`cannot load ${file}: ${e?.message ?? e}: ${old}`) }
if (img.SERVICES_SPEC_VERSION !== 1) fail(old)
const names = (x) => Array.isArray(x) && x.every((n) => typeof n === "string" && NAME.test(n))
if (!Array.isArray(img.SERVICES) || !img.SERVICES.every((x) => typeof x?.id === "string" && names(x.writeCredentials))) fail(`${file} has malformed SERVICES: ${broken}`)
// the leak check below reads WRITE_CREDENTIALS: it must hold every declared write credential
if (!names(img.WRITE_CREDENTIALS) || img.SERVICES.some((x) => x.writeCredentials.some((n) => !img.WRITE_CREDENTIALS.includes(n)))) fail(`${file} has a WRITE_CREDENTIALS without every declared write credential: ${broken}`)
let cfg
try { cfg = JSON.parse(process.env.HARNESS_SERVICES ?? "") } catch { fail(`HARNESS_SERVICES is missing or not JSON: ${differ}`) }
if (!cfg || typeof cfg.services !== "object" || cfg.services === null || Array.isArray(cfg.services)) fail(`HARNESS_SERVICES has no services: ${differ}`)
if (cfg.version !== img.SERVICES_SPEC_VERSION) fail(`HARNESS_SERVICES has version ${JSON.stringify(cfg.version)}, the image ${img.SERVICES_SPEC_VERSION}: ${differ}`)
for (const [id, s] of Object.entries(cfg.services)) {
  const decl = img.SERVICES.find((x) => x.id === id)
  if (!decl) fail(`HARNESS_SERVICES enables ${id}, which the image does not declare: ${differ}`)
  if (!util.isDeepStrictEqual(s?.writeCredentials, decl.writeCredentials)) fail(`${id}\x27s writeCredentials are ${JSON.stringify(s?.writeCredentials)} in HARNESS_SERVICES, ${JSON.stringify(decl.writeCredentials)} in the image: ${differ}`)
}
})().catch((e) => fail(`${e?.message ?? e}: ${differ}`))' "$SERVICES_JS"
# PAIRING: the image's setup
# Pure-core phase 4 (schedules and profile), phase 6 (places), plan 7a (budgets and provider settings), file actions (the
# files settings) and plan 7b (the memory's limits and the memory view): the owner's profile, the schedules, the Git base of
# channel places, the budgets, the provider settings, the files settings and the memory (/config/harness-setup.json, the
# chart's: setup spec 5) and the image that reads them (dist/setup.js) come together. An image without setup.js, or whose
# SETUP_SPEC_VERSION is below 5 or no number, predates the chart (the import error printed first): a file actions image would
# refuse the memory, or run without its limits and without protecting Memory.md, and a plan 7a image would refuse the files
# settings too. One whose SETUP_SPEC_VERSION is above 5 is newer than the chart, and says so (the
# image refuses an older chart's setup in turn, naming the chart). A setup file the image's parseSetup refuses (the jobs'
# requests read beside it) means the two were not shipped together. Each fails the start. The profile's paths then place
# what this script makes and checks, one per line: the test folder (VAULT_EXCLUDE, the test phase's rules), the finance
# folder, the workspace root (vault-mcp's layout: the write guard's root) and the vault server's VAULT_PATHS (empty for
# production's paths: vaultPathsEnv gives none).
SETUP_JS=/naila/packages/harness/dist/setup.js
LAYOUT_JS=/naila/packages/vault-mcp/dist/layout.js
setup=$(node -e '
const fs = require("fs"), path = require("path"), [file, layoutFile, setupFile] = process.argv.slice(1)
const fail = (m) => { console.error(`harness-start: ${m}`); process.exit(2) }
const old = "this naila image predates plan 7b (memory limits and the memory view): deploy the image that ships with this chart, or roll both back (revert the promote merge)"
const SPEC = 5
;(async () => {
let img, layout
try { img = await import(file) } catch (e) { fail(`cannot load ${file}: ${e?.message ?? e}: ${old}`) }
const v = img.SETUP_SPEC_VERSION
if (Number.isInteger(v) && v > SPEC) fail(`this naila image reads setup spec ${v}, newer than this chart\x27s ${SPEC}: deploy the chart that ships with this image, or roll the image back (revert the promote merge)`)
if (v !== SPEC) fail(old)
try { layout = await import(layoutFile) } catch (e) { fail(`cannot load ${layoutFile}: ${e?.message ?? e}: ${old}`) }
let s
try { s = img.parseSetup(fs.readFileSync(setupFile, "utf8"), setupFile, (name) => fs.readFileSync(path.join(path.dirname(setupFile), name), "utf8")) }
catch (e) { fail(`the image refuses this chart\x27s setup: ${e?.message ?? e}`) }
const p = s.profile.paths
console.log([p.testFolder, p.finance, layout.vaultLayout(p).workspaces, layout.vaultPathsEnv(p).VAULT_PATHS ?? ""].join("\n"))
})().catch((e) => fail(`${e?.message ?? e}: ${old}`))' "$SETUP_JS" "$LAYOUT_JS" /config/harness-setup.json) || exit 2
# a line missing reads as empty: the checks below refuse an empty folder (VAULT_PATHS may be empty)
{ IFS= read -r TEST_FOLDER || true; IFS= read -r FINANCE_FOLDER || true; IFS= read -r WORKSPACES || true; IFS= read -r SETUP_VAULT_PATHS || true; } <<< "$setup"
# the test folder and the workspace root go into permission rules and a hook command: one plain relative path each
for v in "$TEST_FOLDER" "$WORKSPACES"; do
  printf '%s' "$v" | grep -qE '^[A-Za-z0-9_-][A-Za-z0-9._-]*(/[A-Za-z0-9_-][A-Za-z0-9._-]*)*$' || die "the image's setup gave the folder '$v': want letters, digits and ._- in plain segments"
done
[ -n "$FINANCE_FOLDER" ] || die "the image's setup gave no finance folder"
if [ "$HARNESS_PHASE" = real ]; then
  case ",${VAULT_EXCLUDE:-}," in *,"$TEST_FOLDER",*) ;; *) die "the real phase needs VAULT_EXCLUDE to name $TEST_FOLDER (the profile's test folder), got '${VAULT_EXCLUDE:-}'" ;; esac
fi
# The vault server must honour VAULT_EXCLUDE, or the real phase's runs would see the test folder (an image older than the
# chart): fail closed. The phrase is the one the server logs at startup when VAULT_EXCLUDE is set.
VAULT_SERVER=/naila/packages/vault-mcp/dist/server.js
if [ -n "${VAULT_EXCLUDE:-}" ] && ! grep -qF 'vault-mcp: VAULT_EXCLUDE supported' "$VAULT_SERVER"; then die "VAULT_EXCLUDE is set but $VAULT_SERVER doesn't support it: this naila image is older than the chart"; fi
# Phase 2 (provider-neutral core): the runs' vault server is started without workers_write (VAULT_WORKERS_WRITE=0, below), and
# the advisor's notes server is read-only (NOTES_READONLY in its worker spec env). An image whose servers predate either would
# silently ignore the variable: fail closed. The phrases are the ones the servers log at startup (roll the chart back with it).
NOTES_SERVER=/naila/packages/vault-mcp/dist/notes-server.js
grep -qF 'vault-mcp: VAULT_WORKERS_WRITE supported' "$VAULT_SERVER" || die "$VAULT_SERVER doesn't support VAULT_WORKERS_WRITE: this naila image is older than the chart"
grep -qF 'finance-notes: NOTES_READONLY supported' "$NOTES_SERVER" || die "$NOTES_SERVER doesn't support NOTES_READONLY: this naila image is older than the chart"
for k in harness-CLAUDE.md harness-settings.json harness-write-guard.mjs settings.json docs-grant.mjs web-guard.mjs; do
  [ -f "/config/$k" ] || die "/config/$k is missing: this chart predates harness mode"
done
# The researcher (one promote ships it in the image and the chart together): the chart's write guard refuses every write in a
# run without HARNESS_WEB_SLOTS, which only an image with the researcher sets, and its web guard carries naila's web-rules
# block byte for byte. An older image would leave every write refused, quietly: fail the start instead (deploy the image that
# ships with this chart, or revert the promote merge to roll both back). The image's rules (dist/floor/web-rules.js) must
# also be the chart's: the web guard's block, imported on its own, has the same web switches (WEB_CAPS), marker, limits and
# texts, judges a few asks (carriesFigures) and a few runs' switches (webRun) alike, and the write guard stops on the same
# marker. An image whose rules still name a web worker (no WEB_CAPS: before pure-core phase 2) differs, and fails the start.
# Pure-core phase 4: both copies judge with the profile's figure words (the setup file's figureWords, as `extra`) and have
# the same built-in ones (FIGURE_WORDS); the probes are the profile's own ("<marker> 1.000" and "12 <magnitude>", each
# refused by both) and four generic ones.
WEB_RULES=/naila/packages/harness/dist/floor/web-rules.js
[ -f "$WEB_RULES" ] || die "$WEB_RULES is missing: this naila image predates the researcher: deploy the image that ships with this chart, or roll both back (revert the promote merge)"
node -e '
const fs = require("fs"), os = require("os"), path = require("path"), util = require("util")
const [rules, adapter, guard, wguard, setupFile] = process.argv.slice(1)
const fail = (m) => { console.error(`harness-start: ${m}`); process.exit(2) }
const old = "this naila image predates the researcher: deploy the image that ships with this chart, or roll both back (revert the promote merge)"
const differ = "the chart\x27s web guard and the image\x27s web rules differ: ship them together"
;(async () => {
const img = await import(rules)
if (typeof img.WEB_RESEARCHED_MARKER !== "string" || !img.WEB_RESEARCHED_MARKER) fail(`${rules} has no WEB_RESEARCHED_MARKER: ${old}`)
if (!fs.existsSync(adapter) || !fs.readFileSync(adapter, "utf8").includes("HARNESS_WEB_SLOTS")) fail(`${adapter} sets no HARNESS_WEB_SLOTS: ${old}`)
const src = fs.readFileSync(guard, "utf8"), B = "// web-rules:begin\n", E = "// web-rules:end\n", i = src.indexOf(B), j = src.indexOf(E)
if (i < 0 || j < i) fail(`${guard} has no web-rules block: ${differ}`)
const d = fs.mkdtempSync(path.join(os.tmpdir(), "web-rules-")), f = path.join(d, "web-rules.mjs")
fs.writeFileSync(f, `import { isIP } from "node:net"\n${src.slice(i + B.length, j)}`)
let ours
try { ours = await import(f) } finally { fs.rmSync(d, { recursive: true, force: true }) }
for (const k of ["WEB_CAPS", "WEB_RESEARCHED_MARKER", "WEB_LIMITS", "WEB_TEXT"]) if (!util.isDeepStrictEqual(ours[k], img[k])) fail(`${k}: ${differ}`)
for (const c of ["web.search,web.open", "web.open", "", "web.search,files.read"]) if (typeof img.webRun !== "function" || ours.webRun(c) !== img.webRun(c)) fail(`webRun(${JSON.stringify(c)}): ${differ}`)
if (!util.isDeepStrictEqual(ours.FIGURE_WORDS, img.FIGURE_WORDS)) fail(`FIGURE_WORDS: ${differ}`)
const extra = JSON.parse(fs.readFileSync(setupFile, "utf8")).profile.figureWords
const own = [...extra.markers.map((m) => `${m} 1.000`), ...extra.magnitudes.map((w) => `12 ${w}`)]
for (const t of [...own, "123456", "12 345 678", "150 million", "BI rate"]) {
  if (typeof img.carriesFigures !== "function") fail(`carriesFigures(${JSON.stringify(t)}): ${differ}`)
  const a = ours.carriesFigures(t, extra), b = img.carriesFigures(t, extra)
  if (a !== b || (own.includes(t) && !a)) fail(`carriesFigures(${JSON.stringify(t)}): ${differ}`)
}
const m = /^const RESEARCHED_MARKER = \x27([^\x27]+)\x27$/m.exec(fs.readFileSync(wguard, "utf8"))
if (!m || m[1] !== img.WEB_RESEARCHED_MARKER) fail(`harness-write-guard.mjs stops on another marker than WEB_RESEARCHED_MARKER: ${differ}`)
})().catch((e) => fail(`${e.message}: ${differ}`))' "$WEB_RULES" /naila/packages/harness/dist/providers/claude-code/adapter.js /config/web-guard.mjs /config/harness-write-guard.mjs /config/harness-setup.json
# The bearers (P6): every enabled service's write credentials (the core's own, HARNESS_SERVICES, checked against the image
# above), each set and not empty. A chart with finance disabled names no finance bearer, so none is needed. The roles' own
# bearers are prepare.js's to check (workers by plan Task 5, for the runtime roles too): a Git role's unset bearer refuses the
# start there, a runtime role's is left out of it.
bearers=$(node -e '
const on = JSON.parse(process.env.HARNESS_SERVICES).services
const names = Object.values(on).flatMap((x) => x.writeCredentials)
const bad = names.filter((n) => typeof n !== "string" || !/^[A-Z][A-Z0-9_]*$/.test(n))
if (bad.length) { console.error(`harness-start: a bearer name is not an env name: ${JSON.stringify(bad)}`); process.exit(2) }
console.log([...new Set(names)].join(" "))') || die "could not list the write credentials from HARNESS_SERVICES"
missing=; for b in $bearers; do [ -n "${!b:-}" ] || missing="${missing:+$missing, }$b"; done
[ -z "$missing" ] || die "a bearer is missing ($missing)"

[ "$(claude --version 2>/dev/null | cut -d' ' -f1)" = "$CLAUDE_VERSION" ] || npm i -g @anthropic-ai/claude-code@$CLAUDE_VERSION
# PAIRING: the image's Claude Code probe
# Plan 7a: what the image's claude-code adapter uses of the CLI (the appended system prompt, session resume, the cache TTL,
# the per-run cap, compaction kept off) was probed offline on one Claude Code version, CC_VERSION in
# dist/providers/claude-code/features.js, and holds for that version alone. The CLI installed above is the chart's
# (claude.version): one the probe never ran would be driven by answers recorded for another, so the start fails unless the
# two are the same, naming both and the fix. An image without features.js, or without a CC_VERSION, predates plan 7a.
FEATURES_JS=/naila/packages/harness/dist/providers/claude-code/features.js
CC_PROBED=$(node -e '
const [file] = process.argv.slice(1)
const fail = (m) => { console.error(`harness-start: ${m}`); process.exit(2) }
const old = "this naila image predates plan 7a (budgets and provider settings): deploy the image that ships with this chart, or roll both back (revert the promote merge)"
import(file).then((m) => {
  if (typeof m.CC_VERSION !== "string" || !/^[0-9]+\.[0-9]+\.[0-9]+$/.test(m.CC_VERSION)) fail(`${file} has no CC_VERSION: ${old}`)
  console.log(m.CC_VERSION)
}, (e) => fail(`cannot load ${file}: ${e?.message ?? e}: ${old}`))' "$FEATURES_JS") || exit 2
CC_INSTALLED=$(claude --version 2>/dev/null | cut -d' ' -f1) || true
[ "$CC_INSTALLED" = "$CC_PROBED" ] || die "Claude Code ${CC_INSTALLED:-(no version)} is installed, but this naila image's Claude Code probe was recorded for $CC_PROBED: set claude.version back to $CC_PROBED, or re-run the probe (plan 7a Task 3) and ship an image recorded for the new version"
# The Runner relies on these; an older CLI would fail every run in a less obvious way. --disallowedTools takes the write tools
# from a run another worker asked (P25), and --settings carries each run's capability settings: without either a run would
# keep tools it must not have, so fail closed.
help=$(claude --help 2>&1 </dev/null) || true
for f in --tools --permission-mode --strict-mcp-config --mcp-config --disallowedTools --settings; do
  printf '%s\n' "$help" | grep -qE -- "(^|[[:space:],])$f([[:space:],=]|\$)" || die "claude $CLAUDE_VERSION has no $f flag"
done

# No login yet: wait for the login page (it doesn't restart this script, it only restarts the running core).
mkdir -p "$C"
if [ ! -f "$C/.credentials.json" ]; then
  echo "harness-start: not logged in; log in at https://naila.nopsqi.dev/harness"
  until [ -f "$C/.credentials.json" ]; do sleep 15; done
  sleep 10   # let `claude auth login` finish writing ~/.claude.json
fi

# Workers from the effective roster (workers by plan): the Git base (/config/harness-workers.json, already resolved for this
# phase by the chart) plus the roles and texts the owner approved, which the core keeps in harness.db (--db). The claude-code
# adapter replaces ~/.claude/agents/ with one agent file per worker (its frontmatter from the spec, the read-only bearer of this
# phase's finance server and the ops one filled in from the env; its effective instructions text as the body), writes each
# worker's work dir (HARNESS_HOME/work/<worker>: the core runs it there) with its agent and model, and _summary's, the effective
# handbooks into /handbooks (--handbooks-out; their Git base --handbooks-base /config/handbooks) and prepared.json (what it
# prepared: the core runs only those), and prints the dirs to trust. It writes no CLAUDE.md (plan 7a): the core appends the
# lead's instructions to each of its runs' system prompt, and prepare.js removes a CLAUDE.md an older image left in a work dir,
# so they arrive once. It refuses (exit 2, nothing written) a Git role's unset bearer or a Git role's agent file that would
# hold a write credential; a runtime role with either is left out. In the test phase every role with a server that serves a
# test copy (the finance server: the bookkeeper today) is also told its budget is a test copy (--test-note: moved into
# prepare.js, so it covers the runtime roles too). prepare_runs runs it, the checks on what it wrote, and the .claude.json
# projects list from the dirs it printed: once before the core's first start, and again before each planned restart (the
# tail). An image whose prepare.js takes no --db predates workers by plan: it would write the Git base only, and the core
# would leave out every approved worker, so the start fails instead.
W=$HARNESS_HOME/work
usage=$(node "$PREPARE" 2>&1 </dev/null) || true
printf '%s' "$usage" | grep -qF -- '[--db ' || die "prepare.js predates workers by plan: deploy the image that ships with this chart, or roll both back (revert the promote merge)"
# No agent file holds a write credential: every one the image declares (WRITE_CREDENTIALS), enabled or not, whose value is in
# the env (only the core keeps them).
wcreds=$(node -e 'import(process.argv[1]).then((m) => { if (!Array.isArray(m.WRITE_CREDENTIALS) || !m.WRITE_CREDENTIALS.every((n) => typeof n === "string" && /^[A-Z][A-Z0-9_]*$/.test(n))) process.exit(2); console.log(m.WRITE_CREDENTIALS.join(" ")) }, (e) => { console.error(String(e?.message ?? e)); process.exit(2) })' "$SERVICES_JS") || die "could not read WRITE_CREDENTIALS from $SERVICES_JS"
# Multi-account: each further claude-subscription account (HARNESS_PROVIDER_ACCOUNTS, the ids after the first, which is ~/.claude
# itself) has its own config dir ~/.claude-accounts/<id> (0700, this uid), where its login (.credentials.json, written by the login
# page, never here) and its own .claude.json state live. Every start copies account 1's static layer into it (agents/ replaced,
# settings.json; both compared byte for byte), links its projects to account 1's session store, so a session resumes on whichever
# account answers (the core's credentialStatus checks exactly these four), and merges .claude.json: its own keys (oauthAccount,
# userID) stay, and onboarding, the trusted dirs and the MCP servers are account 1's (a dir with no .claude.json gets no user-scope
# MCP servers). An id the core would refuse is refused here too.
# A failure in one account's files (a half-written .claude.json, a failed copy, a symlinked dir) never stops the start: that
# account is logged loudly and left incomplete, which the core reads as unusable (credentialStatus), and account 1 and the other
# accounts go on. Only a bad table or a static layer that differs from account 1's after a good copy (the chart as a whole) die.
# .claude.json: its own keys stay, but projects and mcpServers are replaced on every start with account 1's. It is written to a
# temp file in the account dir (0600) and renamed over, so a kill never loses oauthAccount and a planted symlink is replaced, not
# written through; a malformed one is moved aside to .claude.json.bad-<epoch> (0600) and rebuilt fresh.
prepare_account() {
  local id=$1 A=$HOME/.claude-accounts/$1
  if [ -L "$A" ]; then echo "harness-start: account $id: $A is a symlink: skipped, left incomplete" >&2; return 1; fi
  mkdir -p -m 0700 "$A" && chmod 0700 "$A" || { echo "harness-start: account $id: its dir could not be made: left incomplete" >&2; return 1; }
  rm -rf "$A/agents" && cp -R "$C/agents" "$A/agents" || { echo "harness-start: account $id: its agents could not be copied: left incomplete" >&2; return 1; }
  rm -f "$A/settings.json" && cp "$C/settings.json" "$A/settings.json" || { echo "harness-start: account $id: its settings.json could not be copied: left incomplete" >&2; return 1; }
  diff -rq "$C/agents" "$A/agents" >/dev/null && cmp -s "$C/settings.json" "$A/settings.json" || die "account $id: its static layer differs from account 1's"
  if [ -d "$A/projects" ] && [ ! -L "$A/projects" ]; then echo "harness-start: account $id: its own sessions are replaced by the shared store"; rm -rf "$A/projects" || true; fi
  { mkdir -p "$C/projects" && ln -sfn "$C/projects" "$A/projects"; } || { echo "harness-start: account $id: its projects link could not be made: left incomplete" >&2; return 1; }
  node -e '
const fs = require("fs"), [one, f, id] = process.argv.slice(1), o = JSON.parse(fs.readFileSync(one, "utf8"))
let c = {}
const st = fs.lstatSync(f, { throwIfNoEntry: false })
if (st?.isSymbolicLink()) console.error(`harness-start: account ${id}: its .claude.json was a symlink: replaced, not written through`)
else if (st) {
  try { c = JSON.parse(fs.readFileSync(f, "utf8")); if (c === null || typeof c !== "object" || Array.isArray(c)) throw new Error("not an object") }
  catch { const bad = `${f}.bad-${Math.floor(Date.now() / 1000)}`; fs.renameSync(f, bad); fs.chmodSync(bad, 0o600); c = {}; console.error(`harness-start: account ${id}: its .claude.json was malformed: moved to ${bad}, rebuilt fresh`) }
}
c.hasCompletedOnboarding = true
c.projects = o.projects ?? {}
c.mcpServers = o.mcpServers ?? {}
const tmp = `${f}.tmp-${process.pid}`
fs.writeFileSync(tmp, JSON.stringify(c, null, 2), { mode: 0o600, flag: "wx" })
fs.renameSync(tmp, f)' "$C/.claude.json" "$A/.claude.json" "$id" || { echo "harness-start: account $id: its .claude.json could not be merged: left incomplete" >&2; rm -f "$A/.claude.json.tmp-"*; return 1; }
}
prepare_accounts() {
  local ids id
  ids=$(node -e '
const raw = process.env.HARNESS_PROVIDER_ACCOUNTS || "{}"
let a
try { a = JSON.parse(raw)["claude-subscription"] ?? [] } catch { console.error("harness-start: HARNESS_PROVIDER_ACCOUNTS is not JSON"); process.exit(2) }
if (!Array.isArray(a) || a.length > 4 || !a.every((i) => typeof i === "string" && /^[a-z][a-z0-9]{0,15}$/.test(i)) || new Set(a).size !== a.length) { console.error("harness-start: HARNESS_PROVIDER_ACCOUNTS: claude-subscription must list 1 to 4 distinct ids ^[a-z][a-z0-9]{0,15}$"); process.exit(2) }
console.log(a.slice(1).join(" "))') || die "HARNESS_PROVIDER_ACCOUNTS is not usable (its reason is above)"
  [ -n "$ids" ] || return 0
  if [ -L "$HOME/.claude-accounts" ]; then echo "harness-start: $HOME/.claude-accounts is a symlink: every extra account skipped, left incomplete" >&2; return 0; fi
  { mkdir -p -m 0700 "$HOME/.claude-accounts" && chmod 0700 "$HOME/.claude-accounts"; } || { echo "harness-start: $HOME/.claude-accounts could not be made: every extra account skipped, left incomplete" >&2; return 0; }
  for id in $ids; do prepare_account "$id" || true; done
  return 0
}
prepare_runs() {
  local out note=()
  [ "$HARNESS_PHASE" != test ] || note=(--test-note /config/finance-test-note)
  out=$(node "$PREPARE" --spec /config/harness-workers.json --claude-dir "$C" --work-dir "$W" --db "$HARNESS_HOME/harness.db" --phase "$HARNESS_PHASE" "${note[@]}" --handbooks-base /config/handbooks --handbooks-out /handbooks) || die "prepare.js refused the worker spec (its reason is above)"
  [ -n "$out" ] || die "prepare.js printed no work dirs"
  mapfile -t dirs <<< "$out"
  ! grep -l '__MCP_' "$C"/agents/*.md >/dev/null || die "unfilled bearer placeholder in $(grep -l '__MCP_' "$C"/agents/*.md | xargs -n1 basename)"
  if [ "$HARNESS_PHASE" = test ] && grep -q '//assistant-finance:' "$C"/agents/*.md; then die "a worker still points at the real finance server"; fi
  for k in $wcreds; do [ -z "${!k:-}" ] || ! grep -qF -- "${!k}" "$C"/agents/*.md || die "a worker holds a write credential ($k)"; done
  # projects: only the trusted work dirs (user-scope MCP: see below). Written to ~/.claude.json and copied to
  # ~/.claude/.claude.json, where Claude Code looks once CLAUDE_CONFIG_DIR is set.
  node -e '
const fs = require("fs"), [f, byCore, ...dirs] = process.argv.slice(1), c = JSON.parse(fs.readFileSync(f, "utf8"))
const want = byCore === "1" ? [] : ["docs"]
if (want.some((s) => !c.mcpServers?.[s])) { console.error(`harness-start: claude mcp add did not write the ${want.join(" and ")} server(s)`); process.exit(2) }
c.mcpServers = Object.fromEntries(want.map((s) => [s, c.mcpServers[s]]))
c.projects = Object.fromEntries(dirs.map((d) => [d, { hasTrustDialogAccepted: true }]))
fs.writeFileSync(f, JSON.stringify(c, null, 2))' "$HOME/.claude.json" "$DOCS_BY_CORE" "${dirs[@]}"
  cp "$HOME/.claude.json" "$C/.claude.json"
  prepare_accounts
}

# Settings: Naila's (/config/settings.json) plus harness mode's (harness-settings.json: no "ask", since nobody is there to
# answer). The static deny is the floor (whatever a run's switches say) plus Naila's; the static allow is only the core tools
# no switch governs plus ask_worker and propose_plan (P24). Every other allow comes from each run's own settings (--settings),
# which the core generates from the worker's capability switches (P22): Naila's blanket allows (mcp__ops, mcp__finance-read,
# the finance reads, Finance/, every session's tool-results/) are dropped here, since a static allow would reach every run
# (P28). Bare Write and Edit are not denied (a static bare deny beats a run's allow, so files.write could never work): they
# stay closed unless the run's settings allow its own workspace, and the write guard holds them to
# <VAULT_ROOT>/<workspace root>/<worker>/ (the profile's: Naila/Workspace in production), rooted on its command line
# (P18); it also takes NotebookEdit (floor-denied), which it always refuses. Roll back the chart together with the image:
# this chart on an image older than naila 82db432 leaves runs
# without vault, finance or ops reads (safe, degraded), since only the per-run settings allow them; it also converts no documents
# at all (an older image sets no HARNESS_CAPS, and docs-grant --by-caps then denies every path). Docs conversion follows each
# run's switches (docs-grant.mjs --by-caps, failing closed): its own channel's uploads (uploads/<HARNESS_ORIGIN>/, Ruling 16;
# none for a run without an origin, or on an image older than naila 95dd7a2, which sets none), this phase's vault only with vault.read, its
# finance folder for a finance worker with files.read, the worker's own workspace with files.read; minus VAULT_EXCLUDE in the real
# phase. Read, Glob and Grep go through read-guard.mjs --by-origin (Ruling 16): of the uploads only the run's own channel's
# folder, none without HARNESS_ORIGIN, as the core narrows each run's Read allow; `|| exit 2` makes a crash a block. WebFetch
# and WebSearch go through web-guard.mjs --by-worker alone (a quarantined role's web, by the run's switches; the RC lines' entry, which refuses every
# call, is dropped): it, the write guard, the read guard and the docs grant (the last two since the downloads Part C fix
# round, I1) get a 30 s timeout and onFailure "block", since Claude Code lets a call through when a hook times out or fails
# otherwise (each guard also refuses by itself after 15 s). Workers by plan Task 13: the read,
# write and docs hooks also take --private-root <VAULT_ROOT>/Private (after --by-origin, after --root, and after --root before
# --desk/--exclude): every role but a private one in its own folder there is kept out of it, and no search starts at the vault
# root or above Private. Multi-account: the read guard also takes --accounts-root /home/claude/.claude-accounts (right after
# --by-origin; the image's CLAUDE_STATIC_LAYER requires it): every further Claude account's dir is walled but the run's own
# session's tool-results. Test
# phase: no file-tool rule reaches the vault outside /vault/<test folder> (the real finance folder and every other top-level
# entry denied). Real phase: no file tool reads a VAULT_EXCLUDE folder.
case "$VAULT_ROOT" in /*) ;; *) die "VAULT_ROOT must be an absolute path, got '$VAULT_ROOT'" ;; esac
printf '%s' "$VAULT_ROOT" | grep -qE '^/[A-Za-z0-9._/-]+$' || die "VAULT_ROOT may hold only letters, digits and ._/- (it goes into a hook command), got '$VAULT_ROOT'"
# Security review I1, piece 2b: the read guard (Read, Glob, Grep), the docs grant (convert) and the write guard (Edit) ask the
# core before a read runs, POST /core-reads on the core tools port with the run's token (naila CORE_READS_PATH, served beside
# /mcp), and refuse unless it allows: --core-reads http://127.0.0.1:$CORE_TOOLS_PORT/core-reads (both node checks below take it
# as an argument), right after --private-root. The URL is the port's alone, never the run's env.
case "${CORE_TOOLS_PORT:-}" in ''|*[!0-9]*) die "CORE_TOOLS_PORT must be a port number (the read hooks ask the core there), got '${CORE_TOOLS_PORT:-}'" ;; esac
# File actions: the desk (HARNESS_DESK_ROOT, the files sidecar's emptyDir) is a docs root of each run's own desk folder, so the
# docs hook takes it as --desk, after --root and before --exclude. Unset (an older chart): no --desk, no desk docs root.
if [ -n "${HARNESS_DESK_ROOT:-}" ]; then
  printf '%s' "$HARNESS_DESK_ROOT" | grep -qE '^(/[A-Za-z0-9_-][A-Za-z0-9._-]*)+$' || die "HARNESS_DESK_ROOT must be a plain absolute path of letters, digits and ._- (it goes into a hook command), got '$HARNESS_DESK_ROOT'"
fi
node -e '
const fs = require("fs"), [src, patch, dst, phase, root, grant, uploads, exclude, testFolder, finance, workspaces, desk, coreReads] = process.argv.slice(1)
const s = JSON.parse(fs.readFileSync(src, "utf8")), p = s.permissions, h = JSON.parse(fs.readFileSync(patch, "utf8")).permissions
delete p.ask
p.defaultMode = h.defaultMode
p.allow = [...h.allow]
p.deny = p.deny.filter((r) => r !== "Write" && r !== "Edit")
p.deny.push(...h.deny, "Read(//home/claude/.claude/harness/**)")
if (phase === "test") {
  p.deny.push(`Read(//vault/${finance}/**)`)
  let other = []
  try { other = fs.readdirSync("/vault", { withFileTypes: true }).filter((e) => e.name !== testFolder && e.name !== finance) } catch {}
  for (const e of other) p.deny.push(e.isDirectory() ? `Read(//vault/${e.name}/**)` : `Read(//vault/${e.name})`)
}
const excluded = phase === "real" ? (exclude ?? "").split(",").map((e) => e.trim()).filter(Boolean) : []
for (const x of excluded) p.deny.push(`Read(/${root}/${x}/**)`)
const docsExclude = excluded.length ? ` --exclude ${excluded.map((x) => `${root}/${x}`).join(",")}` : ""
const docsDesk = desk ? ` --desk ${desk}` : ""
const pre = (s.hooks ??= {}).PreToolUse ??= []
// Claude Code runs an entry with no matcher, "" or "*" for every tool: it would hook the guarded tools beside their guard, and
// dropping it would drop it for every other tool too, so it fails the start (the check below counts such an entry as well).
const every = (e) => e.matcher === undefined || e.matcher === null || e.matcher === "" || e.matcher === "*"
if (pre.some(every)) { console.error("harness-start: settings.json has a PreToolUse entry with no matcher, \"\" or \"*\" (every tool): give it a matcher"); process.exit(2) }
// each guarded tool keeps one hook: its own entries go, the web guard of the RC lines (no --by-worker) among them
s.hooks.PreToolUse = pre.filter((e) => !/docs|Write|Edit|Read|Glob|Grep|WebFetch|WebSearch/.test(e.matcher))
// workers by plan Task 13: every vault hook takes the private folders of the roles, <VAULT_ROOT>/Private, at a fixed position
// security review I1, piece 2b: and --core-reads <the core endpoint /core-reads> right after it, on the three hooks that read
// downloads Part C fix round, I1: every guard hook (read, docs, write, web) gets the 30 s timeout and onFailure "block"
s.hooks.PreToolUse.push({ matcher: "Read|Glob|Grep", hooks: [{ type: "command", command: `node /config/read-guard.mjs --by-origin --accounts-root /home/claude/.claude-accounts --private-root ${root}/Private --core-reads ${coreReads} || exit 2`, timeout: 30, onFailure: "block" }] })
s.hooks.PreToolUse.push({ matcher: "mcp__docs__convert", hooks: [{ type: "command", command: `node ${grant} --by-caps --uploads ${uploads} --root ${root} --private-root ${root}/Private --core-reads ${coreReads}${docsDesk}${docsExclude} || exit 2`, timeout: 30, onFailure: "block" }] })
s.hooks.PreToolUse.push({ matcher: "^(Write|Edit|MultiEdit|NotebookEdit|mcp__vault__write_inbox|mcp__vault__append_daily|mcp__vault__workers_write|mcp__finance-notes__.*)$", hooks: [{ type: "command", command: `node /config/harness-write-guard.mjs --root ${root}/${workspaces} --private-root ${root}/Private --core-reads ${coreReads} || exit 2`, timeout: 30, onFailure: "block" }] })
s.hooks.PreToolUse.push({ matcher: "WebFetch|WebSearch", hooks: [{ type: "command", command: "node /config/web-guard.mjs --by-worker || exit 2", timeout: 30, onFailure: "block" }] })
fs.writeFileSync(dst, JSON.stringify(s, null, 2))' /config/settings.json /config/harness-settings.json "$C/settings.json" "$HARNESS_PHASE" "$VAULT_ROOT" /config/docs-grant.mjs "$C/uploads" "${VAULT_EXCLUDE:-}" "$TEST_FOLDER" "$FINANCE_FOLDER" "$WORKSPACES" "${HARNESS_DESK_ROOT:-}" "http://127.0.0.1:$CORE_TOOLS_PORT/core-reads"
# The check, failing startup: no test-phase rule reaches the real vault; docs conversion follows the run's switches under this
# phase's roots (docs-grant.mjs --by-caps --root VAULT_ROOT); the deny holds the whole static floor (harness-settings.json, Agent and Bash among it) and, when the image has the capability
# registry, the image's own FLOOR_DENY (a chart older than the image's floor fails closed); the allow holds nothing beyond the
# static core tools (harness-settings.json's allow, mcp__core__ tools only: propose_plan, ask_worker, decision_status,
# propose_capability_change and the self_note tools; engine_info and undo_vault_change come per run, naila only); Write, Edit, MultiEdit, NotebookEdit and the vault and finance-notes servers' write tools go through the write guard rooted at this phase's workspace root (it refuses them all in a run marked researched);
# Read, Glob and Grep through the read guard narrowed to the run's origin channel (--by-origin, Ruling 16); the read, docs and
# write guards each asking the core on 127.0.0.1:CORE_TOOLS_PORT (--core-reads, security review I1 piece 2b); WebFetch and
# WebSearch through the web guard deciding by the run's switches (--by-worker), it, the write guard, the read guard and the docs
# grant with a 30 s timeout and onFailure block, and each of those hook objects holds exactly type, command, timeout and
# onFailure (no async, asyncRewake or if); for
# a layer hook that names a timeout or onFailure, the hook object carries exactly that. Phase 2: the image's
# claude-code adapter states what these static settings must hold for every run (CLAUDE_STATIC_LAYER, compile.js): each of its
# denies, and for each of its hooks every tool of the matcher hooked by exactly one command, matching the hook's regex. An image
# without it (older than the chart) fails the start, as does one without DOCS_ROOTS_ENV (pure core: the docs grant's folders
# come from the engine, HARNESS_DOCS_ROOTS). Phase 3: when the image exports CORE_ALWAYS_TOOLS (capabilities.js),
# harness-settings.json's allow must be exactly that list plus propose_plan and ask_worker.
node -e '
const fs = require("fs"), [f, phase, root, patch, capsjs, layerjs, regjs, testFolder, workspaces, desk, coreReads] = process.argv.slice(1)
const fail = (m) => { console.error(`harness-start: ${m}`); process.exit(2) }
;(async () => {
const s = JSON.parse(fs.readFileSync(f, "utf8")), allow = s.permissions.allow, deny = s.permissions.deny
const bad = phase !== "test" ? [] : allow.filter((r) => {
  if (/^(Read|Glob|Grep|Edit|Write)$/.test(r)) return true
  const m = /^(?:Read|Glob|Grep|Edit|Write)\((.*)\)$/.exec(r); if (!m) return false
  const path = m[1], lit = path.split(/[*?[{]/)[0]
  return (path.startsWith("//vault/") || path === "//vault") ? !path.startsWith(`//vault/${testFolder}/`) : "//vault/".startsWith(lit)
})
if (bad.length) fail(`test-phase runs would be allowed into the real vault: ${bad.join(", ")}`)
// an entry with no matcher, "" or "*" hooks every tool (Claude Code), so it counts for each
const every = (e) => e.matcher === undefined || e.matcher === null || e.matcher === "" || e.matcher === "*"
const hooksOf = (tool) => s.hooks.PreToolUse.filter((e) => every(e) || new RegExp(`^(${e.matcher})$`).test(tool)).flatMap((e) => e.hooks)
const hooked = (tool) => hooksOf(tool).map((x) => x.command)
const docs = hooked("mcp__docs__convert")
const esc = (x) => x.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
if (docs.length !== 1 || !new RegExp(`^node \\S+/docs-grant\\.mjs --by-caps --uploads /\\S+ --root ${esc(root)} --private-root ${esc(root)}/Private --core-reads ${esc(coreReads)}( --desk /\\S+)?( --exclude \\S+)? \\|\\| exit 2$`).test(docs[0]))
  fail("mcp__docs__convert does not follow the run\x27s switches under the phase roots, asking the core (docs-grant.mjs --by-caps --root VAULT_ROOT --private-root VAULT_ROOT/Private --core-reads CORE_READS)")
// file actions: the desk is a docs root exactly when the pod has one (HARNESS_DESK_ROOT), and then as itself
const hasDesk = / --desk (\S+)( --exclude \S+)? \|\| exit 2$/.exec(docs[0])
if ((hasDesk?.[1] ?? "") !== (desk ?? "")) fail(`mcp__docs__convert takes the desk ${hasDesk?.[1] ?? "(none)"}, HARNESS_DESK_ROOT is ${desk || "(unset)"}`)
if (phase === "real" && !/ --exclude \S+ \|\| exit 2$/.test(docs[0])) fail("mcp__docs__convert does not exclude VAULT_EXCLUDE in the real phase")
const h = JSON.parse(fs.readFileSync(patch, "utf8")).permissions
const floor = [...h.deny, "Agent", "Bash"]
if (fs.existsSync(capsjs)) {
  const m = await import(capsjs)
  if (!Array.isArray(m.FLOOR_DENY) || !m.FLOOR_DENY.length) fail(`${capsjs} has no FLOOR_DENY`)
  floor.push(...m.FLOOR_DENY)
  // the static allow is exactly the core tools every run has (CORE_ALWAYS_TOOLS of the image) plus ask_worker and propose_plan
  // (P24): a tool the image moved behind a switch, still allowed here, would reach every run; one it added, missing here,
  // would be denied to every claude-code run. An image without the export (older) skips this.
  if (m.CORE_ALWAYS_TOOLS !== undefined) {
    const isTool = (x) => typeof x === "string" && /^mcp__core__[a-z_]+$/.test(x)
    if (!Array.isArray(m.CORE_ALWAYS_TOOLS) || !m.CORE_ALWAYS_TOOLS.length || !m.CORE_ALWAYS_TOOLS.every(isTool)) fail(`${capsjs} has a malformed CORE_ALWAYS_TOOLS`)
    const want = new Set([...m.CORE_ALWAYS_TOOLS, "mcp__core__propose_plan", "mcp__core__ask_worker"]), have = new Set(h.allow)
    const lack = [...want].filter((x) => !have.has(x)), over = [...have].filter((x) => !want.has(x))
    if (lack.length || over.length) fail(`harness-settings.json\x27s allow is not the image\x27s CORE_ALWAYS_TOOLS plus propose_plan and ask_worker (missing: ${lack.join(", ") || "none"}; extra: ${over.join(", ") || "none"})`)
  }
}
if (!fs.existsSync(layerjs)) fail(`${layerjs} is missing: this naila image is older than the chart (it has no CLAUDE_STATIC_LAYER)`)
const L = (await import(layerjs)).CLAUDE_STATIC_LAYER
const isStr = (x) => typeof x === "string" && x.length > 0
const pin = (x) => (x.timeout === undefined || (Number.isFinite(x.timeout) && x.timeout > 0)) && (x.onFailure === undefined || isStr(x.onFailure))
if (!L || !Array.isArray(L.deny) || !L.deny.length || !L.deny.every(isStr) || !Array.isArray(L.hooks) || !L.hooks.length || !L.hooks.every((x) => x && isStr(x.matcher) && isStr(x.command) && pin(x)))
  fail(`${layerjs} has no well-formed CLAUDE_STATIC_LAYER: this naila image is older than the chart`)
// the docs grant (docs-grant.mjs --by-caps) takes its folders from each run\x27s HARNESS_DOCS_ROOTS, which only an image whose
// adapter exports DOCS_ROOTS_ENV sets: an older image\x27s runs would convert nothing at all, quietly
if ((await import(layerjs)).DOCS_ROOTS_ENV !== "HARNESS_DOCS_ROOTS") fail(`${layerjs} has no DOCS_ROOTS_ENV: this naila image is older than the chart (the docs grant takes its folders from the engine)`)
floor.push(...L.deny)
// a layer hook the settings miss means a chart older than the image (an older image fails the web-rules check before
// this): say which hook, and what to do
const older = "the chart is older than this image: deploy the chart that ships it (one promote)"
for (const x of L.hooks) for (const t of x.matcher.split("|")) {
  const hs = hooksOf(t)
  if (hs.length !== 1 || !new RegExp(x.command).test(hs[0].command)) {
    const flag = /--by-worker/.test(x.command) && !hs.some((h) => /web-guard\.mjs --by-worker/.test(h.command)) ? " web-guard.mjs lacks --by-worker:" : ""
    fail(`${t} is not hooked by exactly one command matching /${x.command}/ (CLAUDE_STATIC_LAYER):${flag} ${older}`)
  }
  if (x.timeout !== undefined && hs[0].timeout !== x.timeout) fail(`${t}\x27s hook has timeout ${hs[0].timeout ?? "none"}, CLAUDE_STATIC_LAYER wants ${x.timeout} s: ${older}`)
  if (x.onFailure !== undefined && hs[0].onFailure !== x.onFailure) fail(`${t}\x27s hook has onFailure ${hs[0].onFailure ?? "none"}, CLAUDE_STATIC_LAYER wants ${x.onFailure}: ${older}`)
}
const missing = [...new Set(floor.filter((r) => !deny.includes(r)))]
if (missing.length) fail(`the runs\x27 settings do not deny the floor: ${missing.join(", ")}`)
const extra = allow.filter((r) => !h.allow.includes(r) || !/^mcp__core__[a-z_]+$/.test(r))
if (extra.length) fail(`the static allow holds more than the core tools: ${extra.join(", ")}`)
const guard = `node /config/harness-write-guard.mjs --root ${root}/${workspaces} --private-root ${root}/Private --core-reads ${coreReads} || exit 2`
// every guard (write, web, read, docs): a 30 s timeout well above the 15 s deadline of each guard, and a guard that fails
// (times out, crashes, prints no verdict) blocks the call (onFailure "block"; without it Claude Code lets the call through)
const blocks = (h) => h.timeout === 30 && h.onFailure === "block"
// and nothing else on the hook object: async (run in the background, its verdict ignored), asyncRewake or if (run only when
// a condition holds) would each let a call through unguarded
const HOOK_KEYS = "command,onFailure,timeout,type"
const exact = (t, h) => { const k = Object.keys(h).sort().join(","); if (k !== HOOK_KEYS) fail(`${t}\x27s hook has the keys ${k}: want exactly type, command, timeout and onFailure`) }
// the tools the write guard must take are the image\x27s (WRITE_GUARD_TOOLS, phase 3: generated from its service declarations);
// the matcher above stays as rendered, so a tool the image adds that it misses fails the start
const WG = (await import(regjs)).WRITE_GUARD_TOOLS
if (!Array.isArray(WG) || !WG.length || !WG.every(isStr)) fail(`${regjs} has no well-formed WRITE_GUARD_TOOLS: this naila image is older than the chart`)
for (const t of WG) { const c = hooksOf(t); if (c.length !== 1 || c[0].command !== guard || !blocks(c[0])) fail(`${t} does not go through the write guard rooted at ${root}/${workspaces} (timeout 30, onFailure block)`); exact(t, c[0]) }
const wguard = "node /config/web-guard.mjs --by-worker || exit 2"
for (const t of ["WebFetch", "WebSearch"]) {
  const c = hooksOf(t)
  if (c.length !== 1 || c[0].command !== wguard) fail(`${t} is not hooked by exactly ${wguard}: web-guard.mjs lacks --by-worker`)
  if (!blocks(c[0])) fail(`${t}\x27s web guard has no 30 s timeout with onFailure block`)
  exact(t, c[0])
}
const rguard = `node /config/read-guard.mjs --by-origin --accounts-root /home/claude/.claude-accounts --private-root ${root}/Private --core-reads ${coreReads} || exit 2`
for (const t of ["Read", "Glob", "Grep"]) { const c = hooked(t); if (c.length !== 1 || c[0] !== rguard) fail(`${t} does not go through the read guard narrowed to the run\x27s origin, walled from every further Claude account\x27s dir, kept out of the private folders and asking the core (read-guard.mjs --by-origin --accounts-root /home/claude/.claude-accounts --private-root ${root}/Private --core-reads ${coreReads})`) }
// downloads Part C fix round, I1: the read guard and the docs grant block when they fail, as the write and web guards do
for (const t of ["Read", "Glob", "Grep", "mcp__docs__convert"]) { const c = hooksOf(t); if (!blocks(c[0])) fail(`${t}\x27s guard has no 30 s timeout with onFailure block`); exact(t, c[0]) }
})().catch((e) => fail(e.message))' "$C/settings.json" "$HARNESS_PHASE" "$VAULT_ROOT" /config/harness-settings.json /naila/packages/harness/dist/capabilities.js /naila/packages/harness/dist/providers/claude-code/compile.js "$SERVICES_JS" "$TEST_FOLDER" "$WORKSPACES" "${HARNESS_DESK_ROOT:-}" "http://127.0.0.1:$CORE_TOOLS_PORT/core-reads"

# The work dirs are prepare.js's (above), the lead's named by the spec (its one role with lead: true); the finance notes
# folder (<VAULT_ROOT>/<the profile's finance folder>) may not exist yet in the test phase: made while finance is enabled.
LEAD=$(node -e '
const leads = (JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).roles ?? []).filter((r) => r?.lead === true).map((r) => r.id)
if (leads.length !== 1 || typeof leads[0] !== "string" || !/^[a-z][a-z0-9-]{0,31}$/.test(leads[0])) process.exit(2)
console.log(leads[0])' /config/harness-workers.json) || die "the roles config has no lead"
mkdir -p "$W/$LEAD" "$W/_summary"
if node -e 'process.exit(Object.hasOwn(JSON.parse(process.env.HARNESS_SERVICES).services, "finance") ? 0 : 1)'; then mkdir -p "$VAULT_ROOT/$FINANCE_FOLDER"; fi
# P17: the chart's write guard stops every tool the image says it must (WRITE_GUARD_TOOLS) in a run marked researched, with the
# image's own refusal (RESEARCHED_WRITE_REFUSED): run as the lead, in a slots folder holding the marker. A tool it lets through
# means a write guard older than the image: fail the start (after the slots folder is removed).
node -e '
const { spawnSync } = require("child_process"), fs = require("fs"), os = require("os"), path = require("path")
const [reg, research, guard, root, lead, workspaces] = process.argv.slice(1)
const fail = (m) => { console.error(`harness-start: ${m}`); process.exit(2) }
;(async () => {
const { WRITE_GUARD_TOOLS } = await import(reg), { RESEARCHED_WRITE_REFUSED } = await import(research).catch((e) => fail(`cannot load ${research} (RESEARCHED_WRITE_REFUSED): ${e?.message ?? e}`))
if (typeof RESEARCHED_WRITE_REFUSED !== "string" || !RESEARCHED_WRITE_REFUSED) fail(`${research} has no RESEARCHED_WRITE_REFUSED: this naila image is older than the chart`)
if (!Array.isArray(WRITE_GUARD_TOOLS) || !WRITE_GUARD_TOOLS.length) fail(`${reg} has no WRITE_GUARD_TOOLS: this naila image is older than the chart`)
const slots = fs.mkdtempSync(path.join(os.tmpdir(), "write-guard-slots-"))
let open
try {
  fs.writeFileSync(path.join(slots, "researched"), "")
  for (const t of WRITE_GUARD_TOOLS) {
    const r = spawnSync(process.execPath, [guard, "--root", `${root}/${workspaces}`, "--private-root", `${root}/Private`], { input: JSON.stringify({ tool_name: t }), encoding: "utf8", timeout: 20000,
      env: { PATH: process.env.PATH, HARNESS_WORKER: lead, HARNESS_WEB_SLOTS: slots } })
    let o
    try { o = JSON.parse(r.stdout).hookSpecificOutput } catch {}
    if (r.status !== 0 || o?.permissionDecision !== "deny" || o?.permissionDecisionReason !== RESEARCHED_WRITE_REFUSED) { open = t; break }
  }
} finally { fs.rmSync(slots, { recursive: true, force: true }) }
if (open !== undefined) fail(`harness-write-guard.mjs does not stop ${open} in a run marked researched: ship them together`)
})().catch((e) => fail(`${e?.message ?? e}: harness-write-guard.mjs and the image\x27s WRITE_GUARD_TOOLS could not be compared`))' "$SERVICES_JS" /naila/packages/harness/dist/research.js /config/harness-write-guard.mjs "$VAULT_ROOT" "$LEAD" "$WORKSPACES"
# Workers by plan Task 13: the chart's read guard keeps the lead out of the private folders. Run as the lead (no private folder
# of its own: the core names one only for a private role's run) with --by-origin --private-root <VAULT_ROOT>/Private, it must
# deny a Read under Private/<the lead's id>/ and under Private/<a probe>/ with the image's PRIVATE_REFUSAL, and a Grep of the
# vault root with its PRIVATE_SEARCH_REFUSAL (floor/paths.js). A guard that lets one through is older than the image.
node -e '
const { spawnSync } = require("child_process")
const [guard, paths, root, lead] = process.argv.slice(1)
const fail = (m) => { console.error(`harness-start: ${m}`); process.exit(2) }
;(async () => {
const { PRIVATE_REFUSAL, PRIVATE_SEARCH_REFUSAL } = await import(paths).catch((e) => fail(`cannot load ${paths} (PRIVATE_REFUSAL): ${e?.message ?? e}`))
if (typeof PRIVATE_REFUSAL !== "string" || !PRIVATE_REFUSAL || typeof PRIVATE_SEARCH_REFUSAL !== "string" || !PRIVATE_SEARCH_REFUSAL) fail(`${paths} has no PRIVATE_REFUSAL or PRIVATE_SEARCH_REFUSAL: this naila image is older than the chart`)
if (!/^[a-z][a-z0-9-]*$/.test(lead ?? "")) fail("read-guard.mjs does not deny the private folders: ship it with the image")
const pr = `${root}/Private`
for (const [call, want] of [[{ tool_name: "Read", tool_input: { file_path: `${pr}/${lead}/x.md` } }, PRIVATE_REFUSAL],
                            [{ tool_name: "Read", tool_input: { file_path: `${pr}/harness-start-probe/x.md` } }, PRIVATE_REFUSAL],
                            [{ tool_name: "Grep", tool_input: { pattern: "x", path: root } }, PRIVATE_SEARCH_REFUSAL]]) {
  const r = spawnSync(process.execPath, [guard, "--by-origin", "--accounts-root", "/home/claude/.claude-accounts", "--private-root", pr], { input: JSON.stringify({ ...call, cwd: "/" }), encoding: "utf8", timeout: 20000,
    env: { PATH: process.env.PATH, HARNESS_WORKER: lead } })
  let o
  try { o = JSON.parse(r.stdout).hookSpecificOutput } catch {}
  if (r.status !== 0 || o?.permissionDecision !== "deny" || o?.permissionDecisionReason !== want) fail("read-guard.mjs does not deny the private folders: ship it with the image")
}
})().catch((e) => fail(`${e?.message ?? e}: read-guard.mjs and the image\x27s private texts could not be compared`))' /config/read-guard.mjs /naila/packages/harness/dist/floor/paths.js "$VAULT_ROOT" "$LEAD"
# The core reads the same spec: its workers, their models (engine_info) and servers.
export HARNESS_WORKER_SPEC=/config/harness-workers.json

# User-scope MCP: none (workers by plan Task 13, call 12: each run gets its own vault server from the core, in its own MCP
# config, with VAULT_OWNER for a private role's run; a user-scope one an older chart added is removed); projects: only the
# trusted work dirs, which prepare_runs writes (above) after each prepare.
# Docs (Rulings 19, 21): the sidecar listens only on its socket in /run/docs-sock and answers only the bearer in /run/docs-token; the core
# alone gives each run docs, as the stdio relay (docs-relay.js) in the run's own MCP config, which reads the bearer itself. So
# docs has no user-scope entry, and the bearer never lands on the home volume, in a config, an env or a command line. An image
# older than that core (no dist/docs-relay.js, P24) runs the old docs server too, on 127.0.0.1 with no bearer: it keeps the
# user-scope entry with none, as before this chart.
claude mcp remove vault --scope user >/dev/null 2>&1 || true
claude mcp remove docs --scope user >/dev/null 2>&1 || true
DOCS_BY_CORE=1; [ -f /naila/packages/harness/dist/docs-relay.js ] || DOCS_BY_CORE=0
if [ "$DOCS_BY_CORE" = 0 ]; then
  echo "harness-start: this naila image predates the docs bearer (Ruling 19): the runs keep the user-scope docs entry, with no bearer"
  claude mcp add --transport http docs --scope user http://127.0.0.1:3002/mcp >/dev/null
fi

# The core keeps MCP_FINANCE_READ_TOKEN and MCP_OPS_TOKEN: its own loop opens the workers' servers with them, by name.
# No child inherits them (stdio servers get a base env plus their named env, Claude Code runs an explicit list; its
# runs read them from the agent files above). Each channel's secret is in GATEWAY_SECRETS (which the core reads, so
# the pattern leaves it set); the per-channel copies go.
for v in $(compgen -v | grep -E '^GATEWAY_[A-Z0-9_]+_SECRET$'); do unset "$v"; done
export CLAUDE_CONFIG_DIR=$C CLAUDE_BIN=$HOME/.npm-global/bin/claude
cd "$HARNESS_HOME"
# The core runs as this script's child (workers by plan §4): on a planned restart (exit 75, once the core is quiet after an
# approved worker or text change) the runs are prepared again from the effective roster and the core starts again, in the same
# container (no kubelet restart, no backoff, no restart alert). Any other exit ends the container as before (the login
# sidecar's restart: it stops the core, the container ends, kubelet starts it again). SIGTERM and SIGINT go on to the core,
# and the container exits with the core's code.
prepare_runs
pid=
stop() { trap - TERM INT; local code=143; if [ -n "$pid" ]; then kill -TERM "$pid" 2>/dev/null || true; code=0; wait "$pid" || code=$?; fi; exit "$code"; }
trap stop TERM INT
while :; do
  node "$MAIN" & pid=$!
  code=0; wait "$pid" || code=$?
  [ "$code" = 75 ] || exit "$code"
  echo "harness-start: planned restart"
  prepare_runs
done

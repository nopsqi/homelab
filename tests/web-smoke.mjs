// The web channel's live smoke check, run in the harness pod's web container (it reads nothing of the owner's: statuses,
// counts and place refs only):
//   KUBECONFIG=~/.kube/config kubectl -n assistant exec -i deploy/assistant-harness -c web -- node --input-type=module - < tests/web-smoke.mjs
// It checks that the gateway's health endpoint answers and has the core's directory, that the core's directory (asked with
// this gateway's own bearer, the request it sends itself) lists a place for every conversation, and that requests without
// Cloudflare Access's JWT, or with a forged one, are refused. Prints PASS or FAIL lines and exits 1 on any FAIL.
const port = process.env.PORT || '8080'
const gw = `http://127.0.0.1:${port}`
const results = []
const check = (name, ok, detail = '') => results.push(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? `: ${detail}` : ''}`)

try {
  const r = await fetch(`${gw}/healthz`)
  const b = await r.json().catch(() => ({}))
  check('health answers', r.status === 200 && b.ok === true, `status ${r.status}`)
  check('the gateway has the core directory', b.ready === true, `ready ${b.ready}`)
} catch (e) { check('health answers', false, String(e.message)) }

for (const [name, headers] of [
  ['no JWT is refused', {}],
  ['a forged JWT is refused', { 'Cf-Access-Jwt-Assertion': 'eyJhbGciOiJSUzI1NiJ9.eyJlbWFpbCI6Im5vYm9keSJ9.c2ln', 'X-Requested-With': 'naila' }],
]) {
  for (const path of ['/', '/api/state']) {
    try {
      const r = await fetch(`${gw}${path}`, { headers, redirect: 'manual' })
      check(`${name} (${path})`, r.status === 401 || r.status === 403, `status ${r.status}`)
    } catch (e) { check(`${name} (${path})`, false, String(e.message)) }
  }
}

try {
  const r = await fetch(`${process.env.CORE_URL}/api/v3/directory`, {
    method: 'POST',
    headers: { authorization: `Bearer ${process.env.GATEWAY_SECRET}`, 'content-type': 'application/json' },
    body: JSON.stringify({ places: { supports: ['create', 'delete', 'unlink', 'adopt'] }, files: { maxFileBytes: 26214400, maxRequestBytes: 26214400, maxFiles: 10 } }),
  })
  const d = await r.json().catch(() => ({}))
  check('the core serves the web channel its directory', r.status === 200, `status ${r.status}`)
  const places = Array.isArray(d.places) ? d.places : []
  const conversations = Array.isArray(d.conversations) ? d.conversations.map((c) => (typeof c === 'string' ? c : c.id)) : []
  const placed = new Set(places.map((p) => p.conversation))
  console.log(`places: ${places.map((p) => `${p.conversation}=${p.ref}`).join(' ')}`)
  for (const c of ['naila', 'pool', 'finance-bookkeeper', 'finance-advisor', 'ops-oncall']) check(`a web place for ${c}`, placed.has(c))
  const missing = conversations.filter((c) => !placed.has(c))
  check('every conversation has a web place', missing.length === 0, missing.length ? `missing ${missing.join(', ')}` : `${conversations.length} conversations`)
} catch (e) { check('the core serves the web channel its directory', false, String(e.message)) }

console.log(results.join('\n'))
process.exit(results.some((l) => l.startsWith('FAIL')) ? 1 : 0)

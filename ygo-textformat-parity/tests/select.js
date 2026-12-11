'use strict'
// Pick the hidden corpus from the generated candidates.
//   agree     = the target (oracle) tree matches Yjs on the case; only these can be graded
//   sensitive = agree and the base tree does NOT match Yjs (the case detects the missing fix)
//   regress   = agree and the base tree already matches (guards against collateral damage)
// Usage: node select.js candidates.json report_target.json report_base.json out_cases.json SENSITIVE REGRESS
const fs = require('fs')
const [cand, tgt, base, out, S, R] = process.argv.slice(2)
const cases = JSON.parse(fs.readFileSync(cand, 'utf8'))
const bad = (p) => new Set(JSON.parse(fs.readFileSync(p, 'utf8')).failed.map((f) => f.id))
const tBad = bad(tgt); const bBad = bad(base)
const agree = cases.filter((c) => !tBad.has(c.id))
const sensitive = agree.filter((c) => bBad.has(c.id))
const regress = agree.filter((c) => !bBad.has(c.id))

// Keep the mix of kinds, shortest scripts first within each kind so failures are readable.
function take (list, n) {
	const byKind = {}
	for (const c of list) (byKind[c.kind] = byKind[c.kind] || []).push(c)
	for (const k of Object.keys(byKind)) byKind[k].sort((a, b) => a.ops.length - b.ops.length)
	const kinds = Object.keys(byKind)
	const picked = []
	for (let i = 0; picked.length < n; i++) {
		let any = false
		for (const k of kinds) if (byKind[k][i]) { picked.push(byKind[k][i]); any = true; if (picked.length >= n) break }
		if (!any) break
	}
	return picked
}
const chosen = [...take(sensitive, Number(S)), ...take(regress, Number(R))]
fs.writeFileSync(out, JSON.stringify(chosen))
const count = (l, f) => l.filter(f).length
console.log(JSON.stringify({
	candidates: cases.length, agree: agree.length, targetDisagrees: tBad.size,
	sensitiveAvailable: sensitive.length, regressAvailable: regress.length,
	chosen: chosen.length, chosenSensitive: count(chosen, (c) => bBad.has(c.id)),
	kinds: Object.fromEntries(['single', 'multi2', 'multi3'].map((k) => [k, count(chosen, (c) => c.kind === k)])),
}, null, 1))

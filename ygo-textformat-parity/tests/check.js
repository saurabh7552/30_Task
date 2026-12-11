'use strict'
// Compare the ygo driver's output with the corpus expectations.
// Usage: node check.js cases.json results.json report.json
const fs = require('fs')
const L = require('./lib.js')
const cases = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'))
const results = Object.fromEntries(JSON.parse(fs.readFileSync(process.argv[3], 'utf8')).map((r) => [r.id, r]))
const failed = []
let pass = 0
for (const c of cases) {
	const why = L.compare(c.expected, results[c.id])
	if (why === null) pass++; else failed.push({ id: c.id, kind: c.kind, why: why.slice(0, 300) })
}
fs.writeFileSync(process.argv[4], JSON.stringify({ cases: cases.length, matched: pass, differ: failed.length, failed }, null, 1))
console.log(`cases: ${cases.length}, matched: ${pass}, differ: ${failed.length}`)
for (const f of failed.slice(0, 8)) console.log(`FAIL ${f.id} (${f.kind}): ${f.why}`)

'use strict'
// Generates differential candidates: random single-peer and multi-peer text-formatting
// scripts, executed on Yjs while they are generated, so the recorded expectation is
// whatever Yjs does. Usage: node gen_corpus.js <firstSeed> <count> <out.json>
//
// Attribute objects list their keys sorted: Yjs orders a caller's markers by key
// insertion, ygo by sorted key (a documented difference this task does not test).
const fs = require('fs')
const L = require('./lib.js')
const { Y } = L

const KEYS = ['bold', 'color', 'italic', 'link', 'size']
const VALS = { bold: [true, null], color: ['red', 'blue', null], italic: [true, null], link: ['u', 'v', null], size: [12, 14, null] }
const TEXTS = ['a', 'bc', 'xyz', 'Q', 'hello', 'ab']
const EMBEDS = [{ img: 1 }, { img: 2 }, { video: 'x' }, { n: 3 }]

function gen (seed) {
	const rnd = L.mulberry32(seed)
	const int = (n) => Math.floor(rnd() * n)
	const pick = (a) => a[int(a.length)]
	const chance = (p) => rnd() < p

	const attrs = () => {
		const ks = KEYS.filter(() => chance(0.45))
		if (!ks.length) ks.push(pick(KEYS))
		const o = {}
		for (const k of ks.slice(0, 2)) o[k] = pick(VALS[k])
		return o
	}

	const kind = pick(['single', 'multi2', 'multi2', 'multi3'])
	const clients = kind === 'single' ? { A: 9 } : kind === 'multi2' ? { A: 1, B: 2 } : { A: 1, B: 2, C: 3 }
	const peers = Object.keys(clients)
	const docs = {}
	for (const p of peers) { docs[p] = new Y.Doc(); docs[p].clientID = clients[p] }
	const ops = []
	const trace = []
	const record = (o) => {
		if (o.k === 'sync') L.sync(docs, o); else L.apply(docs[o.p].getText('t'), o)
		ops.push(o)
		trace.push(peers.slice().sort().map((p) => docs[p].getText('t').toDelta()))
	}
	const len = (p) => docs[p].getText('t').length

	const localOp = (p) => {
		const n = len(p)
		const r = rnd()
		const opt = (o) => { if (chance(0.6)) o.a = attrs(); return o }
		if (n === 0 || r < 0.25) return opt({ p, k: 'ins', i: int(n + 1), s: pick(TEXTS) })
		if (r < 0.37) return opt({ p, k: 'emb', i: int(n + 1), v: pick(EMBEDS) })
		if (r < 0.57) { const i = int(n); return { p, k: 'fmt', i, n: 1 + int(Math.min(n - i, 5)), a: attrs() } }
		if (r < 0.72) { const i = int(n); return { p, k: 'del', i, n: 1 + int(Math.min(n - i, 4)) } }
		const d = []
		let left = n
		for (let c = 1 + int(3); c > 0; c--) {
			const w = rnd()
			if (w < 0.35 && left > 0) { const k = 1 + int(left); left -= k; const x = { retain: k }; if (chance(0.5)) x.attributes = attrs(); d.push(x) }
			else if (w < 0.55 && left > 0) { const k = 1 + int(left); left -= k; d.push({ delete: k }) }
			else if (w < 0.8) { const x = { insert: pick(TEXTS) }; if (chance(0.5)) x.attributes = attrs(); d.push(x) }
			else { const x = { insert: pick(EMBEDS) }; if (chance(0.5)) x.attributes = attrs(); d.push(x) }
		}
		return { p, k: 'delta', d }
	}

	record({ p: 'A', k: 'ins', i: 0, s: pick(TEXTS) + pick(TEXTS), ...(chance(0.7) ? { a: attrs() } : {}) })
	const syncAll = () => {
		for (const f of peers) for (const t of peers) if (f !== t) record({ k: 'sync', from: f, to: t, v2: chance(0.3) })
	}
	if (kind === 'single') {
		for (let s = 3 + int(6); s > 0; s--) record(localOp('A'))
	} else {
		syncAll()
		for (let round = 1 + int(3); round > 0; round--) {
			for (const p of peers) for (let s = int(3); s > 0; s--) record(localOp(p))
			const pairs = []
			for (const f of peers) for (const t of peers) if (f !== t) pairs.push([f, t])
			for (let s = 1 + int(pairs.length); s > 0; s--) { const [f, t] = pick(pairs); record({ k: 'sync', from: f, to: t, v2: chance(0.3) }) }
		}
		syncAll(); syncAll()
	}
	const final = peers.slice().sort().map((p) => ({ peer: p, v1: L.hex(Y.encodeStateAsUpdate(docs[p])) }))
	return { id: `s${seed}`, kind, clients, ops, expected: { trace, final } }
}

const [first, count, out] = [Number(process.argv[2]), Number(process.argv[3]), process.argv[4]]
const cases = []
for (let s = first; s < first + count; s++) cases.push(gen(s))
fs.writeFileSync(out, JSON.stringify(cases))
console.log(`wrote ${cases.length} candidates to ${out}`)

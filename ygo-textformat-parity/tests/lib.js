'use strict'
// Shared helpers for the ygo-textformat-parity verifier: Yjs replay, delta and state
// normalisation, result comparison. Yjs is resolved from ./vendor (bundled with the
// tests) so the verifier never trusts a node_modules the agent could have edited.
const path = require('path')
let Y
try { Y = require(path.join(__dirname, 'vendor', 'node_modules', 'yjs')) } catch (e) { Y = require('yjs') }

const hex = (u8) => Buffer.from(u8).toString('hex')
const unhex = (h) => Uint8Array.from(Buffer.from(h, 'hex'))

function mulberry32 (a) {
	return function () {
		a |= 0; a = a + 0x6D2B79F5 | 0
		let t = Math.imul(a ^ a >>> 15, 1 | a)
		t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t
		return ((t ^ t >>> 14) >>> 0) / 4294967296
	}
}

// Yjs insertText adds a null for every current attribute to the object it is given,
// so each call gets a copy and the recorded script stays as written.
function apply (t, op) {
	const o = structuredClone(op)
	switch (o.k) {
		case 'ins': return o.a === undefined ? t.insert(o.i, o.s) : t.insert(o.i, o.s, o.a)
		case 'emb': return o.a === undefined ? t.insertEmbed(o.i, o.v) : t.insertEmbed(o.i, o.v, o.a)
		case 'fmt': return t.format(o.i, o.n, o.a)
		case 'del': return t.delete(o.i, o.n)
		case 'delta': return t.applyDelta(o.d)
	}
	throw new Error('unknown op ' + o.k)
}

function sync (docs, o) {
	const from = docs[o.from]; const to = docs[o.to]
	if (o.v2) Y.applyUpdateV2(to, Y.encodeStateAsUpdateV2(from, Y.encodeStateVector(to)))
	else Y.applyUpdate(to, Y.encodeStateAsUpdate(from, Y.encodeStateVector(to)))
}

function stable (v) {
	if (Array.isArray(v)) return '[' + v.map(stable).join(',') + ']'
	if (v && typeof v === 'object') return '{' + Object.keys(v).sort().map((k) => JSON.stringify(k) + ':' + stable(v[k])).join(',') + '}'
	return JSON.stringify(v)
}

// Yjs splits a text run at every live format marker, even one that changes nothing;
// join adjacent string runs with equal attributes before comparing.
function normDelta (d) {
	const out = []
	for (const op of d) {
		const prev = out[out.length - 1]
		if (prev && typeof prev.insert === 'string' && typeof op.insert === 'string' &&
			stable(prev.attributes || {}) === stable(op.attributes || {})) {
			prev.insert += op.insert
			continue
		}
		const c = { insert: op.insert }
		if (op.attributes && Object.keys(op.attributes).length) c.attributes = op.attributes
		out.push(c)
	}
	return stable(out)
}

// Re-encode a state through a fresh Yjs doc so benign encoder differences (adjacent
// deleted structs merged or not) cannot matter; origins, right origins, content and
// the delete set all survive the round trip.
function canon (h, v2) {
	const d = new Y.Doc()
	if (v2) Y.applyUpdateV2(d, unhex(h)); else Y.applyUpdate(d, unhex(h))
	return hex(Y.encodeStateAsUpdate(d))
}

// Replay a case on Yjs: returns { trace, final }.
function runYjs (c) {
	const docs = {}
	for (const [p, id] of Object.entries(c.clients)) { docs[p] = new Y.Doc(); docs[p].clientID = id }
	const peers = Object.keys(c.clients).sort()
	const trace = []
	for (const o of c.ops) {
		if (o.k === 'sync') sync(docs, o); else apply(docs[o.p].getText('t'), o)
		trace.push(peers.map((p) => docs[p].getText('t').toDelta()))
	}
	const final = peers.map((p) => ({ peer: p, v1: hex(Y.encodeStateAsUpdate(docs[p])) }))
	return { trace, final }
}

// Compare ygo's result with the expectation; returns null when equal, else a reason.
function compare (exp, got) {
	if (!got) return 'no result'
	if (got.error) return 'error: ' + got.error
	if (got.trace.length !== exp.trace.length) return 'trace length'
	for (let i = 0; i < exp.trace.length; i++) {
		for (let j = 0; j < exp.trace[i].length; j++) {
			if (normDelta(exp.trace[i][j]) !== normDelta(got.trace[i][j])) {
				return `step ${i} peer ${j}: want ${normDelta(exp.trace[i][j])} got ${normDelta(got.trace[i][j])}`
			}
		}
	}
	for (let j = 0; j < exp.final.length; j++) {
		const want = canon(exp.final[j].v1, false)
		try {
			if (canon(got.final[j].v1, false) !== want) return `peer ${exp.final[j].peer} final V1 state differs`
			if (canon(got.final[j].v2, true) !== want) return `peer ${exp.final[j].peer} final V2 state differs`
		} catch (e) {
			return `peer ${exp.final[j].peer} state does not decode: ${e.message}`
		}
	}
	return null
}

module.exports = { Y, hex, unhex, mulberry32, apply, sync, stable, normDelta, canon, runYjs, compare }

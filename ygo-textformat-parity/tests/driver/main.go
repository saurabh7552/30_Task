// Command driver replays differential text-formatting scripts against ygo's
// public API and writes what ygo produced, for tests/check.js to compare with
// Yjs. It uses exported API only, so it builds against any tree that keeps the
// crdt package's public surface.
//
//	go run ./zzdriver cases.json results.json
package main

import (
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"sort"

	"github.com/reearth/ygo/crdt"
)

type op struct {
	P    string           `json:"p"`
	K    string           `json:"k"`
	I    int              `json:"i"`
	N    int              `json:"n"`
	S    string           `json:"s"`
	V    any              `json:"v"`
	A    map[string]any   `json:"a"`
	D    []map[string]any `json:"d"`
	From string           `json:"from"`
	To   string           `json:"to"`
	V2   bool             `json:"v2"`
}

type testCase struct {
	ID      string            `json:"id"`
	Clients map[string]uint64 `json:"clients"`
	Ops     []op              `json:"ops"`
}

type finalState struct {
	Peer string `json:"peer"`
	V1   string `json:"v1"`
	V2   string `json:"v2"`
}

type result struct {
	ID    string         `json:"id"`
	Trace [][]any        `json:"trace"`
	Final []finalState   `json:"final"`
	Error string         `json:"error,omitempty"`
}

// jsNumbers turns integral float64s into int64s so a JSON-decoded 1 encodes as
// the integer Yjs writes for the JS number 1.
func jsNumbers(v any) any {
	switch x := v.(type) {
	case float64:
		if x == math.Trunc(x) && math.Abs(x) < 1<<31 {
			return int64(x)
		}
	case map[string]any:
		out := make(map[string]any, len(x))
		for k, e := range x {
			out[k] = jsNumbers(e)
		}
		return out
	case []any:
		out := make([]any, len(x))
		for i, e := range x {
			out[i] = jsNumbers(e)
		}
		return out
	}
	return v
}

func toDeltas(raw []map[string]any) []crdt.Delta {
	out := make([]crdt.Delta, 0, len(raw))
	for _, m := range raw {
		var d crdt.Delta
		if v, ok := m["insert"]; ok {
			d.Op, d.Insert = crdt.DeltaOpInsert, jsNumbers(v)
		} else if v, ok := m["delete"]; ok {
			d.Op, d.Delete = crdt.DeltaOpDelete, int(v.(float64))
		} else if v, ok := m["retain"]; ok {
			d.Op, d.Retain = crdt.DeltaOpRetain, int(v.(float64))
		}
		if a, ok := m["attributes"]; ok {
			d.Attributes = jsNumbers(a).(map[string]any)
		}
		out = append(out, d)
	}
	return out
}

func apply(doc *crdt.Doc, o op) {
	txt := doc.GetText("t")
	var a crdt.Attributes
	if o.A != nil {
		a = jsNumbers(o.A).(map[string]any)
	}
	doc.Transact(func(txn *crdt.Transaction) {
		switch o.K {
		case "ins":
			txt.Insert(txn, o.I, o.S, a)
		case "emb":
			txt.InsertEmbed(txn, o.I, jsNumbers(o.V), a)
		case "fmt":
			txt.Format(txn, o.I, o.N, a)
		case "del":
			txt.Delete(txn, o.I, o.N)
		case "delta":
			txt.ApplyDelta(txn, toDeltas(o.D))
		default:
			panic("unknown op " + o.K)
		}
	})
}

func deltaJSON(doc *crdt.Doc) any {
	d := doc.GetText("t").ToDelta()
	ops := make([]map[string]any, 0, len(d))
	for _, x := range d {
		m := map[string]any{"insert": x.Insert}
		if len(x.Attributes) > 0 {
			m["attributes"] = x.Attributes
		}
		ops = append(ops, m)
	}
	return ops
}

func run(c testCase) (res result) {
	res.ID = c.ID
	defer func() {
		if r := recover(); r != nil {
			res.Error = fmt.Sprint("panic: ", r)
		}
	}()
	peers := make([]string, 0, len(c.Clients))
	docs := map[string]*crdt.Doc{}
	for p, id := range c.Clients {
		peers = append(peers, p)
		docs[p] = crdt.New(crdt.WithClientID(crdt.ClientID(id)))
	}
	sort.Strings(peers)
	for _, o := range c.Ops {
		if o.K == "sync" {
			from, to := docs[o.From], docs[o.To]
			var err error
			if o.V2 {
				err = crdt.ApplyUpdateV2(to, crdt.EncodeStateAsUpdateV2(from, to.StateVector()), nil)
			} else {
				err = crdt.ApplyUpdateV1(to, crdt.EncodeStateAsUpdateV1(from, to.StateVector()), nil)
			}
			if err != nil {
				res.Error = "sync: " + err.Error()
				return
			}
		} else {
			apply(docs[o.P], o)
		}
		step := make([]any, 0, len(peers))
		for _, p := range peers {
			step = append(step, deltaJSON(docs[p]))
		}
		res.Trace = append(res.Trace, step)
	}
	for _, p := range peers {
		res.Final = append(res.Final, finalState{
			Peer: p,
			V1:   hex.EncodeToString(crdt.EncodeStateAsUpdateV1(docs[p], nil)),
			V2:   hex.EncodeToString(crdt.EncodeStateAsUpdateV2(docs[p], nil)),
		})
	}
	return
}

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: driver cases.json results.json")
		os.Exit(2)
	}
	raw, err := os.ReadFile(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	var cases []testCase
	if err := json.Unmarshal(raw, &cases); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	out := make([]result, 0, len(cases))
	for _, c := range cases {
		out = append(out, run(c))
	}
	b, err := json.Marshal(out)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	if err := os.WriteFile(os.Args[2], b, 0o644); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

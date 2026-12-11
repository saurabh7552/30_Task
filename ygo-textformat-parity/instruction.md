We embed `ygo` (a Go port of the Yjs CRDT library) in a collaborative editor, and our Go and JavaScript clients share documents. The rich-text type, `crdt.YText`, is the one place where the two keep drifting apart: the same sequence of edits gives a different formatted document, or a different encoded state, depending on which implementation ran it. When a JS client and a Go peer exchange updates, the formatting then comes out differently on each side, and the Go side's state no longer matches what Yjs would have produced.

`/workspace/repo` is the ygo checkout we run today. Yjs 13.6.30 is installed for reference (`require('yjs')` works in `node`; the packages are under `/opt/ygo-node/node_modules`), and the repo's `testutil/` directory has scripts that already drive it. We want `YText` in `/workspace/repo` to behave like Yjs on the surface below, for any sequence of edits, not just the ones you try.

**Surface**

Documents hold one `YText`, named `t`. Edits are made through these calls, each in its own transaction:

- `Insert` (with attributes, with an empty attribute map, and with none), `InsertEmbed` (the same three ways), `Format`, `Delete`, and `ApplyDelta` with retain, insert (text or embed, with or without attributes) and delete entries, including attributes set to `nil` to clear them;
- exchanging state between peers with `EncodeStateAsUpdateV1` / `EncodeStateAsUpdateV2` against the other peer's state vector and `ApplyUpdateV1` / `ApplyUpdateV2`, in any order, so that peers edit concurrently and receive each other's edits (including deletions that remove formatted text) at any point.

Scripts of these calls, on one peer or on two or three peers, must produce what the same script produces in Yjs:

- after **every step**, each peer's `ToDelta()` (adjacent text runs with identical attributes may be reported joined);
- at the end, each peer's full state, `EncodeStateAsUpdateV1(doc, nil)` and `EncodeStateAsUpdateV2(doc, nil)`. These are compared structure for structure (item ids, origins, right origins, content and delete set); how your encoder splits or merges adjacent deleted ranges does not matter.

Attribute maps in scripts always list their keys in sorted order, and peers use fixed client ids. How Yjs and ygo order several attribute keys the caller gave in a different order is not part of this.

**What we remember from the Yjs side of the last sync meeting** (incomplete, and not precise; Yjs is the specification wherever these disagree):

- Inserting formatted text next to existing formatting, and inserting embeds, should leave the same formatting around the new content as Yjs does, including what happens to attributes the call does not name.
- Formatting that a remote deletion leaves empty should end up tidied the way Yjs tidies it, at the point where Yjs does it, for local and remote edits alike.
- Two peers that hold the same history should end up with identical bytes whichever order they applied it in.

Run Yjs on your own scripts and compare with ygo until you cannot find a difference.

Constraints:

- The result must be real Go code in `/workspace/repo`. Your tree is checked without `node` or `/opt/ygo-node` available, so it must not start other programs, call or embed Yjs, or carry JavaScript or wasm. A tree with any file over 2 MiB, or that grew by more than 1 MiB over the original checkout, is rejected.
- `go build ./...` must keep working. Keeping internal package APIs unchanged is not required; update or remove existing tests where they contradict Yjs.
- Other behaviour of the library should stay as it is today.

#!/bin/bash
# Reference solution: the upstream change set 3f207e38..ccc8f790 (reearth/ygo #295), source files only
# (tests, fixtures, changelog and the generator are left out).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
git apply --whitespace=nowarn <<'UPSTREAM_PATCH'
diff --git a/crdt/abstract_type.go b/crdt/abstract_type.go
index 54da65d..22aae0f 100644
--- a/crdt/abstract_type.go
+++ b/crdt/abstract_type.go
@@ -85,6 +85,16 @@ type abstractType struct {
 	// workloads in plain-text documents. Once true, stays true.
 	hasFormatting bool
 
+	// cleanFormatting is Yjs's _hasFormatting, which gates the remote format
+	// cleanup. Unlike hasFormatting it is not carried over when a root
+	// placeholder is first accessed, as Yjs's new YText starts without it.
+	cleanFormatting bool
+
+	// fmtGen counts integrations and deletions of this type's format
+	// markers; attrCache is valid only for the generation it was taken at.
+	fmtGen    uint64
+	attrCache attrsAfterCache
+
 	// markers is a small cache of (rendered index → *Item) search markers,
 	// modelled on Yjs's ArraySearchMarker, replacing the old posCache. Capped
 	// at maxSearchMarker entries. The write path (findMarkerMut, called from
diff --git a/crdt/delete_set.go b/crdt/delete_set.go
index f423f60..46b4ecd 100644
--- a/crdt/delete_set.go
+++ b/crdt/delete_set.go
@@ -1,6 +1,7 @@
 package crdt
 
 import (
+	"cmp"
 	"slices"
 	"sort"
 )
@@ -16,8 +17,8 @@ type DeleteRange struct {
 type DeleteSet struct {
 	clients map[ClientID][]DeleteRange
 	// order, when non-nil, lists clients in first-add order (Yjs DeleteSet's
-	// Map order), which UndoManager replays in. Only transaction and undo
-	// stack sets keep it, so sets built from the store compare equal.
+	// Map order; for a decoded set, encoded order), which deletes are applied
+	// and replayed in. Sets built from the store leave it nil.
 	order []ClientID
 }
 
@@ -111,9 +112,9 @@ func (ds *DeleteSet) Clients() []ClientID {
 	return out
 }
 
-// orderedClients returns ds's clients in first-add order, then any unordered
-// ones (all of a decoded set's) ascending. order holds each client of
-// ds.clients at most once.
+// orderedClients returns ds's clients in first-add (for a decoded set,
+// encoded) order, then any unordered ones ascending. order holds each client
+// of ds.clients at most once.
 func (ds *DeleteSet) orderedClients() []ClientID {
 	out := make([]ClientID, len(ds.order), len(ds.clients))
 	copy(out, ds.order)
@@ -134,6 +135,21 @@ func (ds *DeleteSet) orderedClients() []ClientID {
 	return append(out, rest...)
 }
 
+// retryPendingDs reapplies the store's parked deletions in the order Yjs
+// re-reads its encoded pending delete set: clients descending, ranges sorted.
+func retryPendingDs(txn *Transaction) {
+	store := txn.doc.store
+	pending := store.pendingDs
+	store.pendingDs = newDeleteSet()
+	pending.order = make([]ClientID, 0, len(pending.clients))
+	for c := range pending.clients {
+		pending.order = append(pending.order, c)
+		pending.sortAndCompact(c)
+	}
+	slices.SortFunc(pending.order, func(a, b ClientID) int { return cmp.Compare(b, a) })
+	store.pendingDs = pending.applyToPartial(txn)
+}
+
 // applyToPartial applies delete-set entries whose target items are
 // integrated, and returns a new DeleteSet containing entries whose
 // target items are absent (or the uncovered suffix of a range whose
@@ -149,7 +165,8 @@ func (ds *DeleteSet) orderedClients() []ClientID {
 // may under-park ranges spanning a gap.
 func (ds *DeleteSet) applyToPartial(txn *Transaction) DeleteSet {
 	unresolvable := newDeleteSet()
-	for client, ranges := range ds.clients {
+	for _, client := range ds.orderedClients() {
+		ranges := ds.clients[client]
 		items := txn.doc.store.clients[client]
 		if len(items) == 0 {
 			// No items for this client — entire set of ranges is unresolvable.
diff --git a/crdt/doc.go b/crdt/doc.go
index f025a2f..bd85a0f 100644
--- a/crdt/doc.go
+++ b/crdt/doc.go
@@ -333,6 +333,7 @@ func (d *Doc) upgradeRawType(raw *rawType, dst sharedType, name string) {
 	at := dst.baseType()
 	*at = raw.abstractType // copy all fields (doc, start, itemMap, length, item, name)
 	at.owner = dst
+	at.cleanFormatting = false
 	for item := at.start; item != nil; item = item.Right {
 		item.Parent = at
 	}
@@ -474,6 +475,7 @@ func buildPhase2(d *Doc, txn *Transaction) func() {
 			}
 		}
 	}
+	txn.typeObserved = len(fireFns) > 0
 
 	// Snapshot deep-observer chains.
 	type deepEntry struct {
@@ -545,6 +547,9 @@ func buildPhase2(d *Doc, txn *Transaction) func() {
 		for _, fn := range fireFns {
 			fn()
 		}
+		if txn.afterTypeObservers != nil {
+			txn.afterTypeObservers()
+		}
 		for _, de := range deepSnap {
 			for _, fn := range de.fns {
 				fn(txn)
@@ -623,6 +628,24 @@ func (d *Doc) transactInternal(ctx context.Context, fn func(*Transaction) error,
 			phase2 = buildPhase2(d, txn)
 		}
 
+		// Yjs cleans up the format markers a remote change left redundant
+		// after the change's observers, in a follow-up local transaction,
+		// and GCs the change only then. A type observer may give a text its
+		// first marker, so with type observers to fire the gate waits.
+		deferGC := false
+		if r == nil && !txn.Local {
+			if needsFormattingCleanup(txn) {
+				txn.formatCleanup, deferGC = true, true
+			} else if txn.typeObserved && changedText(txn) {
+				txn.afterTypeObservers = func() {
+					d.mu.Lock()
+					txn.formatCleanup = needsFormattingCleanup(txn)
+					d.mu.Unlock()
+				}
+				deferGC = true
+			}
+		}
+
 		// #78 H1 — Auto-GC at transaction commit. Runs AFTER buildPhase2 so
 		// the observer Deltas have already been computed against the original
 		// content; runs BEFORE Unlock so other goroutines never see partially-
@@ -634,7 +657,7 @@ func (d *Doc) transactInternal(ctx context.Context, fn func(*Transaction) error,
 		// Yjs handles this with a per-item keep flag; we take the conservative
 		// position of disabling auto-GC entirely while any UndoManager is
 		// registered. RunGC remains available as the explicit manual entry point.
-		if d.gc && d.undoManagerCount == 0 {
+		if d.gc && d.undoManagerCount == 0 && !deferGC {
 			gcTxnDeleteSet(d, txn)
 		}
 
@@ -645,6 +668,10 @@ func (d *Doc) transactInternal(ctx context.Context, fn func(*Transaction) error,
 		txn.done = true
 		d.mu.Unlock()
 
+		if deferGC {
+			// Runs even if an observer panics, as Yjs runs the cleanup.
+			defer d.afterRemoteObservers(txn)
+		}
 		if phase2 != nil {
 			phase2()
 		}
diff --git a/crdt/item.go b/crdt/item.go
index b500c16..c5d0aa5 100644
--- a/crdt/item.go
+++ b/crdt/item.go
@@ -215,6 +215,9 @@ func (item *Item) integrate(txn *Transaction, offset int) {
 		item.Parent.length += item.Content.Len()
 		if item.Right != nil {
 			if hint > 0 {
+				if l := item.Left; l != nil && (l.Deleted || !l.Content.IsCountable()) {
+					item.Parent.dropUncountedMarkersAt(hint)
+				}
 				item.Parent.updateMarkerChanges(hint, item.Content.Len())
 			} else {
 				item.Parent.clearMarkers()
@@ -301,6 +304,8 @@ func (item *Item) integrate(txn *Transaction, offset int) {
 	// so their deletes skip the walk entirely (#86 final fix).
 	if _, ok := item.Content.(*ContentFormat); ok && item.Parent != nil {
 		item.Parent.hasFormatting = true
+		item.Parent.fmtGen++
+		item.Parent.cleanFormatting = true
 	}
 
 	// If this item wraps a nested type, set the back-pointer so the type
@@ -405,6 +410,9 @@ func (item *Item) delete(txn *Transaction) {
 		return
 	}
 	item.Deleted = true
+	if _, ok := item.Content.(*ContentFormat); ok && item.Parent != nil {
+		item.Parent.fmtGen++
+	}
 	if item.Parent != nil && item.Content.IsCountable() {
 		item.Parent.length -= item.Content.Len()
 		if !txn.Local {
diff --git a/crdt/search_marker.go b/crdt/search_marker.go
index 78d865a..b436131 100644
--- a/crdt/search_marker.go
+++ b/crdt/search_marker.go
@@ -318,6 +318,18 @@ func (t *abstractType) updateMarkerChanges(index, delta int) {
 	}
 }
 
+// dropUncountedMarkersAt drops markers on non-countable items at rendered
+// index: one there may sit on either side of an item inserted after a
+// non-countable neighbour, so updateMarkerChanges cannot tell whether to
+// shift it.
+func (t *abstractType) dropUncountedMarkersAt(index int) {
+	for i := len(t.markers) - 1; i >= 0; i-- {
+		if m := t.markers[i]; m.index == index && m.item != nil && !m.item.Content.IsCountable() {
+			t.markers = append(t.markers[:i], t.markers[i+1:]...)
+		}
+	}
+}
+
 // clearMarkers drops every search marker. Always safe: a subsequent lookup
 // simply falls back to a cold walk and repopulates markers. markerTimestamp is
 // intentionally left monotonic across clears.
diff --git a/crdt/snapshot.go b/crdt/snapshot.go
index 7c7dbfe..b738c6d 100644
--- a/crdt/snapshot.go
+++ b/crdt/snapshot.go
@@ -70,6 +70,7 @@ func DecodeSnapshot(data []byte) (*Snapshot, error) {
 	if err != nil {
 		return nil, wrapUpdateErr(err)
 	}
+	ds.order = nil // a snapshot's delete set is only queried, so it matches one built from the store
 
 	n, err := dec.ReadVarUint()
 	if err != nil {
diff --git a/crdt/transaction.go b/crdt/transaction.go
index 7f31ef1..902edba 100644
--- a/crdt/transaction.go
+++ b/crdt/transaction.go
@@ -59,6 +59,13 @@ type Transaction struct {
 	// TransactContext. Exposed via the Ctx() method so fn can poll for
 	// cancellation.
 	ctx context.Context
+	// formatCleanup marks a remote transaction whose format cleanup runs
+	// once its observers have fired; afterTypeObservers, when set, decides
+	// it after the type observers (typeObserved: there are some), where
+	// Yjs does.
+	formatCleanup      bool
+	typeObserved       bool
+	afterTypeObservers func()
 }
 
 // Ctx returns the context associated with this transaction. Transactions
diff --git a/crdt/undo.go b/crdt/undo.go
index 77816fb..792cf39 100644
--- a/crdt/undo.go
+++ b/crdt/undo.go
@@ -89,7 +89,10 @@ func WithTrackedOrigins(origins ...any) UndoManagerOption {
 // UndoManager tracks local transactions on one or more shared types and
 // provides Undo / Redo operations. Only transactions originating on this
 // peer (txn.Local == true) are captured; applied remote updates are ignored
-// whatever their origin. (Yjs gates on trackedOrigins alone.)
+// whatever their origin. (Yjs gates on trackedOrigins alone.) With the
+// default tracked origins it does capture the local, nil-origin transaction
+// that cleans up format markers after a remote edit to formatted text, as
+// Yjs's UndoManager does.
 //
 // Undo inverts the most recent captured change: insertions are deleted and
 // deletions are restored. Redo re-applies the most recently undone change.
diff --git a/crdt/update.go b/crdt/update.go
index 6e29762..a2594f6 100644
--- a/crdt/update.go
+++ b/crdt/update.go
@@ -47,6 +47,9 @@ func EncodeStateAsUpdateV1(doc *Doc, sv StateVector) []byte {
 }
 
 // ApplyUpdateV1 decodes and integrates a V1 binary update into doc.
+// When it changes formatted text, a local transaction with a nil origin may
+// follow it, once its observers have fired, to clean up the format markers it
+// left redundant, as in Yjs, with its own update and observer callbacks.
 func ApplyUpdateV1(doc *Doc, update []byte, origin any) error {
 	var applyErr error
 	doc.Transact(func(txn *Transaction) {
@@ -95,6 +98,9 @@ func withParked(doc *Doc, sv StateVector, state []byte,
 }
 
 // ApplyUpdateV2 decodes and integrates a Yjs V2 binary update into doc.
+// When it changes formatted text, a local transaction with a nil origin may
+// follow it, once its observers have fired, to clean up the format markers it
+// left redundant, as in Yjs, with its own update and observer callbacks.
 func ApplyUpdateV2(doc *Doc, update []byte, origin any) error {
 	var applyErr error
 	doc.Transact(func(txn *Transaction) {
@@ -465,7 +471,9 @@ func encodeDeleteSet(enc *encoding.Encoder, ds DeleteSet) {
 	for c := range ds.clients {
 		clients = append(clients, c)
 	}
-	sort.Slice(clients, func(i, j int) bool { return clients[i] < clients[j] })
+	// Yjs writes delete set clients in descending order, and applies a delete
+	// set in its encoded order.
+	sort.Slice(clients, func(i, j int) bool { return clients[i] > clients[j] })
 	enc.WriteVarUint(uint64(len(clients)))
 	for _, c := range clients {
 		ranges := ds.clients[c]
@@ -787,10 +795,7 @@ func drainPending(txn *Transaction) {
 	// pendingDs may be drainable even if pending items aren't — integrated
 	// items from this update might be targets of previously-parked deletes.
 	if len(txn.doc.store.pendingDs.clients) > 0 {
-		pending := txn.doc.store.pendingDs
-		txn.doc.store.pendingDs = newDeleteSet()
-		stillUnresolvable := pending.applyToPartial(txn)
-		txn.doc.store.pendingDs = stillUnresolvable
+		retryPendingDs(txn)
 	}
 
 	// Drain pending items whose dependencies have been satisfied by
@@ -849,10 +854,7 @@ func drainPending(txn *Transaction) {
 		// Retry pendingDs — freshly-integrated items may now be targets
 		// of previously-parked delete entries.
 		if progressed && len(txn.doc.store.pendingDs.clients) > 0 {
-			pending := txn.doc.store.pendingDs
-			txn.doc.store.pendingDs = newDeleteSet()
-			stillUnresolvable := pending.applyToPartial(txn)
-			txn.doc.store.pendingDs = stillUnresolvable
+			retryPendingDs(txn)
 		}
 		if !progressed {
 			// No progress this pass — infinite-loop guard. Items remain parked.
@@ -1247,7 +1249,7 @@ func decodeTypeContent(dec *encoding.Decoder, doc *Doc, typeClass byte) (*abstra
 }
 
 func decodeDeleteSet(dec *encoding.Decoder) (DeleteSet, error) {
-	ds := newDeleteSet()
+	ds := newOrderedDeleteSet()
 	n, err := dec.ReadVarUint()
 	if err != nil {
 		return ds, err
@@ -1277,6 +1279,9 @@ func decodeDeleteSet(dec *encoding.Decoder) (DeleteSet, error) {
 			if err != nil {
 				return ds, err
 			}
+			if _, seen := ds.clients[client]; !seen {
+				ds.order = append(ds.order, client) // Yjs applies a delete set in its encoded order
+			}
 			ds.clients[client] = append(ds.clients[client], DeleteRange{Clock: clock, Len: length})
 		}
 	}
diff --git a/crdt/update_v2.go b/crdt/update_v2.go
index 83d2654..3867b4b 100644
--- a/crdt/update_v2.go
+++ b/crdt/update_v2.go
@@ -878,10 +878,7 @@ func applyV2Txn(txn *Transaction, update []byte) (retErr error) {
 	// pendingDs may be drainable even if pending items aren't — integrated
 	// items from this update might be targets of previously-parked deletes.
 	if len(txn.doc.store.pendingDs.clients) > 0 {
-		pendingDs := txn.doc.store.pendingDs
-		txn.doc.store.pendingDs = newDeleteSet()
-		stillUnresolvable := pendingDs.applyToPartial(txn)
-		txn.doc.store.pendingDs = stillUnresolvable
+		retryPendingDs(txn)
 	}
 
 	// Drain pending items whose dependencies have been satisfied by
@@ -940,10 +937,7 @@ func applyV2Txn(txn *Transaction, update []byte) (retErr error) {
 		// Retry pendingDs — freshly-integrated items may now be targets
 		// of previously-parked delete entries.
 		if progressed && len(txn.doc.store.pendingDs.clients) > 0 {
-			pendingDs := txn.doc.store.pendingDs
-			txn.doc.store.pendingDs = newDeleteSet()
-			stillUnresolvable := pendingDs.applyToPartial(txn)
-			txn.doc.store.pendingDs = stillUnresolvable
+			retryPendingDs(txn)
 		}
 		if !progressed {
 			// No progress this pass — infinite-loop guard. Items remain parked.
@@ -1254,7 +1248,7 @@ func decodeTypeContentV2(dec *v2Decoder, doc *Doc, typeRef byte) (*abstractType,
 }
 
 func decodeDeleteSetV2(dec *v2Decoder) (DeleteSet, error) {
-	ds := newDeleteSet()
+	ds := newOrderedDeleteSet()
 	n, err := dec.restDec.ReadVarUint()
 	if err != nil {
 		return ds, err
@@ -1285,6 +1279,9 @@ func decodeDeleteSetV2(dec *v2Decoder) (DeleteSet, error) {
 			if err != nil {
 				return ds, err
 			}
+			if _, seen := ds.clients[client]; !seen {
+				ds.order = append(ds.order, client) // Yjs applies a delete set in its encoded order
+			}
 			ds.clients[client] = append(ds.clients[client], DeleteRange{Clock: clock, Len: length})
 		}
 	}
diff --git a/crdt/ytext.go b/crdt/ytext.go
index 4e889a9..b6d0b8f 100644
--- a/crdt/ytext.go
+++ b/crdt/ytext.go
@@ -3,7 +3,9 @@ package crdt
 import (
 	"encoding/json"
 	"fmt"
+	"maps"
 	"reflect"
+	"slices"
 	"sort"
 	"strings"
 )
@@ -298,23 +300,16 @@ func (txt *YText) Len() int { return txt.length }
 
 // Insert inserts text at logical character position index.
 //
-// Attribute semantics (#71 vectors A2 + A3, v1.13.0):
+// Attribute semantics match Yjs's YText.insert:
 //
-//   - When attrs is nil or empty, the new text inherits whatever
-//     ContentFormat markers are in effect at the cursor position
-//     (computed via currentAttributesAt). Typing at the end of bold
-//     text continues being bold without the caller passing {bold:true}
-//     explicitly. Matches Yjs JS's insertText inheritance behavior.
+//   - When attrs is nil or empty, the new text inherits the formatting in
+//     effect at the cursor: typing at the end of bold text stays bold. (Yjs
+//     inherits only when the attributes argument is omitted; an explicit {}
+//     there clears every attribute.)
 //
-//   - When attrs is non-empty, the difference between attrs and the
-//     cursor's currentAttributes drives marker emission. Opening
-//     markers are inserted for keys that need to change; after the
-//     text item, negating closing markers are emitted to revert to the
-//     pre-insert state. Without these closers, formatting would bleed
-//     rightward through subsequent retained text — the A3 gap pre-fix.
-//
-// Keys whose requested value already matches the current state produce no
-// markers (empty diff = no work).
+//   - When attrs is non-empty, the text carries exactly attrs: every attribute
+//     in effect at the cursor that attrs does not name is cleared for the
+//     insert, and closing markers restore the surrounding formatting after it.
 func (txt *YText) Insert(txn *Transaction, index int, text string, attrs Attributes) {
 	checkUTF8("YText.Insert", "text", text)
 	attrs = checkTextAttrs("YText.Insert", attrs)
@@ -328,94 +323,23 @@ func (txt *YText) Insert(txn *Transaction, index int, text string, attrs Attribu
 		return
 	}
 	t := &txt.abstractType
+	if len(attrs) > 0 {
+		t.insertText(txn, t.findTextPos(txn, index), NewContentString(text), attrs, true)
+		return
+	}
+
+	// Inheriting insert: no markers, so the cursor's attributes are never
+	// needed — skipping that O(n) walk keeps typing in a long doc near O(1).
 	left, offset := t.leftNeighbourAt(index)
 	if offset > 0 {
 		splitItem(txn, left, offset)
 		// left is now the left half; left.Right is the right half.
 	}
 	// Anchor after any adjacent tombstones (Yjs text-insert parity, #160).
-	left = t.skipDeletedForTextAnchor(left)
-
-	// Fast path: when caller passed nil/empty attrs, there's nothing to diff,
-	// no markers to emit, and the new text inherits surrounding formatting
-	// via the existing markers in the linked list — ToDelta walks them as it
-	// emits the new text. Skipping currentAttributesAt here is what keeps
-	// sequential typing in a long doc at near-O(1) per Insert instead of
-	// degrading to O(n²) — currentAttributesAt itself is O(n) (walks from
-	// txt.start to the anchor).
-	type diffEntry struct {
-		key    string
-		newVal any
-		oldVal any // currentAttrs[key], or nil if absent
-		hadKey bool
-	}
-	var diff []diffEntry
-	if len(attrs) > 0 {
-		// Caller passed explicit attrs — we need currentAttributes to compute
-		// which keys actually need an open/close pair around the insert.
-		currentAttrs := txt.currentAttributesAt(left)
-
-		// Deterministic emission order — Go map iteration is randomized, but
-		// linked-list order is observable, so sort keys.
-		keys := make([]string, 0, len(attrs))
-		for k := range attrs {
-			keys = append(keys, k)
-		}
-		sort.Strings(keys)
-		for _, k := range keys {
-			newVal := attrs[k]
-			oldVal, hadKey := currentAttrs[k]
-			// Treat (absent in current) and (newVal == nil) as the same state
-			// — both mean "no formatting for this key." No marker needed.
-			if !hadKey && newVal == nil {
-				continue
-			}
-			// reflect.DeepEqual safely compares any JSON-decoded value
-			// (including []any / map[string]any), where `==` would panic.
-			same := hadKey && reflect.DeepEqual(oldVal, newVal)
-			if same {
-				continue
-			}
-			diff = append(diff, diffEntry{key: k, newVal: newVal, oldVal: oldVal, hadKey: hadKey})
-		}
-	}
-
-	var origin *ID
-	var originRight *ID
-	if left != nil {
-		end := left.ID.Clock + uint64(left.Content.Len()) - 1
-		origin = &ID{Client: left.ID.Client, Clock: end}
-		if left.Right != nil {
-			id := left.Right.ID
-			originRight = &id
-		}
-	} else if t.start != nil {
-		id := t.start.ID
-		originRight = &id
-	}
-
-	clock := txn.doc.store.NextClock(txn.doc.clientID)
-
-	// Opening markers — one per key whose value needs to change.
-	for _, d := range diff {
-		fmtItem := &Item{
-			ID:          ID{Client: txn.doc.clientID, Clock: clock},
-			Origin:      origin,
-			OriginRight: originRight,
-			Left:        left,
-			Parent:      t,
-			Content:     NewContentFormat(d.key, d.newVal),
-		}
-		fmtItem.integrate(txn, 0)
-		left = fmtItem
-		origin = &ID{Client: fmtItem.ID.Client, Clock: fmtItem.ID.Clock}
-		originRight = nil
-		clock = txn.doc.store.NextClock(txn.doc.clientID)
-	}
-
-	// The text item itself.
+	left, cur := t.skipDeletedForTextAnchor(left)
+	origin, originRight := itemOrigins(left, t)
 	item := &Item{
-		ID:          ID{Client: txn.doc.clientID, Clock: clock},
+		ID:          ID{Client: txn.doc.clientID, Clock: txn.doc.store.NextClock(txn.doc.clientID)},
 		Origin:      origin,
 		OriginRight: originRight,
 		Left:        left,
@@ -428,103 +352,9 @@ func (txt *YText) Insert(txn *Transaction, index int, text string, attrs Attribu
 		t.insertHint = index
 	}
 	item.integrate(txn, 0)
-
-	// Negating (closing) markers — for each diff key, revert to the pre-insert
-	// state. If the key was absent in currentAttrs, emit a nil-value marker
-	// (which deletes the key from currentAttributes going forward). If the key
-	// had a prior value, emit a marker carrying that value (restoring it).
-	//
-	// Without this loop, the opened attributes would bleed past the inserted
-	// text into subsequent retained content — the A3 gap.
-	if len(diff) > 0 {
-		left = item
-		// Origin must be the LAST clock of the text item (item.ID.Clock + Len - 1),
-		// not the first — otherwise YATA places the closer mid-text rather than
-		// immediately after.
-		origin = &ID{
-			Client: item.ID.Client,
-			Clock:  item.ID.Clock + uint64(item.Content.Len()) - 1,
-		}
-		if left.Right != nil {
-			rid := left.Right.ID
-			originRight = &rid
-		} else {
-			originRight = nil
-		}
-		clock = txn.doc.store.NextClock(txn.doc.clientID)
-
-		for _, d := range diff {
-			var revertVal any
-			if d.hadKey {
-				revertVal = d.oldVal
-			}
-			closeItem := &Item{
-				ID:          ID{Client: txn.doc.clientID, Clock: clock},
-				Origin:      origin,
-				OriginRight: originRight,
-				Left:        left,
-				Parent:      t,
-				Content:     NewContentFormat(d.key, revertVal),
-			}
-			closeItem.integrate(txn, 0)
-			left = closeItem
-			origin = &ID{Client: closeItem.ID.Client, Clock: closeItem.ID.Clock}
-			originRight = nil
-			clock = txn.doc.store.NextClock(txn.doc.clientID)
-		}
-	}
-}
-
-// currentAttributesAt computes the format state in effect at the cursor
-// position immediately AFTER `anchor`. Walks from txt.start to anchor,
-// applying each live ContentFormat marker in linked-list order. Tombstoned
-// markers are skipped — they no longer contribute to the formatting state.
-//
-// When anchor is nil, the cursor is BEFORE any item (insertion at the
-// document start), so no markers can be in effect — returns an empty map
-// without walking the list. Without this early exit, the loop would walk
-// the whole document and return the end-state attrs instead of the
-// start-state attrs.
-//
-// Added in v1.13.0 (#71 vectors A2 + A3). The caller is responsible for
-// not invoking this with stale anchor pointers; YText.Insert calls it
-// immediately after leftNeighbourAt.
-//
-// Marker-era fast path (#181): a ContentFormat item can only ever exist if
-// hasFormatting is true (item.go sets it the first time one integrates, and
-// it is sticky), so when hasFormatting is false the walk below is guaranteed
-// to find nothing and always returns an empty map — we can skip it entirely
-// rather than walk from txt.start to anchor. This is what keeps a first-ever
-// attrs-carrying Insert on an otherwise-plain document O(1) instead of O(n);
-// once any formatting exists, the exact walk resumes so scattered markers
-// anywhere before anchor are still picked up correctly (search markers only
-// track rendered position, not accumulated attribute state, so they cannot
-// safely shortcut this in general). Gated on t.disableMarkers too
-// so the force-cold test seam still exercises the full walk.
-func (txt *YText) currentAttributesAt(anchor *Item) Attributes {
-	t := &txt.abstractType
-	if !t.disableMarkers && !t.hasFormatting {
-		return make(Attributes)
-	}
-	attrs := make(Attributes)
-	if anchor == nil {
-		return attrs
-	}
-	for item := txt.start; item != nil; item = item.Right {
-		if !item.Deleted {
-			if cf, ok := item.Content.(*ContentFormat); ok {
-				if cf.Val == nil {
-					delete(attrs, cf.Key)
-				} else {
-					attrs[cf.Key] = cf.Val
-				}
-			}
-		}
-		if item == anchor {
-			break
-		}
+	if cur != nil {
+		t.cacheAttrsAfter(item, *cur)
 	}
-	return attrs
 }
 
 // InsertEmbed inserts an embedded object (image, formula, video metadata, or
@@ -532,9 +362,9 @@ func (txt *YText) currentAttributesAt(anchor *Item) Attributes {
 // embed counts as one UTF-16 code unit in the document's length, matching
 // Yjs JS's `YText.insertEmbed` semantics.
 //
-// attrs may carry inline attributes that apply ONLY to this embed item.
-// They are emitted as opening + closing ContentFormat markers around the
-// embed so subsequent inserts are unaffected. Pass nil for an unstyled embed.
+// The embed carries exactly attrs, as in Yjs: every attribute in effect at the
+// cursor that attrs does not name is cleared for it, so an embed inside bold
+// text is not bold unless attrs says so. Pass nil for an unstyled embed.
 // Like attribute values, embed is stored in the form V1 and V2 both encode
 // (see Attributes) and InsertEmbed panics on a value with none, such as a
 // shared type (YMap, YText, ...).
@@ -553,93 +383,7 @@ func (txt *YText) InsertEmbed(txn *Transaction, index int, embed any, attrs Attr
 		return
 	}
 	t := &txt.abstractType
-	left, offset := t.leftNeighbourAt(index)
-	if offset > 0 {
-		splitItem(txn, left, offset)
-	}
-	// Anchor after any adjacent tombstones (Yjs text-insert parity, #160).
-	left = t.skipDeletedForTextAnchor(left)
-
-	var origin *ID
-	var originRight *ID
-	if left != nil {
-		end := left.ID.Clock + uint64(left.Content.Len()) - 1
-		origin = &ID{Client: left.ID.Client, Clock: end}
-		if left.Right != nil {
-			id := left.Right.ID
-			originRight = &id
-		}
-	} else if t.start != nil {
-		id := t.start.ID
-		originRight = &id
-	}
-
-	clock := txn.doc.store.NextClock(txn.doc.clientID)
-
-	// Opening attr markers — same pattern as Insert with attrs.
-	if len(attrs) > 0 {
-		for k, v := range attrs {
-			fmtItem := &Item{
-				ID:          ID{Client: txn.doc.clientID, Clock: clock},
-				Origin:      origin,
-				OriginRight: originRight,
-				Left:        left,
-				Parent:      t,
-				Content:     NewContentFormat(k, v),
-			}
-			fmtItem.integrate(txn, 0)
-			left = fmtItem
-			origin = &ID{Client: fmtItem.ID.Client, Clock: fmtItem.ID.Clock}
-			originRight = nil
-			clock = txn.doc.store.NextClock(txn.doc.clientID)
-		}
-	}
-
-	// The embed item itself.
-	item := &Item{
-		ID:          ID{Client: txn.doc.clientID, Clock: clock},
-		Origin:      origin,
-		OriginRight: originRight,
-		Left:        left,
-		Parent:      t,
-		Content:     NewContentEmbed(embed),
-	}
-	if index > 0 {
-		t.insertHint = index
-	}
-	item.integrate(txn, 0)
-
-	// Closing (negating) attr markers — without these the attrs would bleed
-	// into subsequent content. Unlike Insert (which currently doesn't emit
-	// negated attrs — that's the deferred A3 work), InsertEmbed scopes attrs
-	// to the embed exactly, so we always close here.
-	if len(attrs) > 0 {
-		left = item
-		origin = &ID{Client: item.ID.Client, Clock: item.ID.Clock}
-		if left.Right != nil {
-			rid := left.Right.ID
-			originRight = &rid
-		} else {
-			originRight = nil
-		}
-		clock = txn.doc.store.NextClock(txn.doc.clientID)
-
-		for k := range attrs {
-			closeItem := &Item{
-				ID:          ID{Client: txn.doc.clientID, Clock: clock},
-				Origin:      origin,
-				OriginRight: originRight,
-				Left:        left,
-				Parent:      t,
-				Content:     NewContentFormat(k, nil),
-			}
-			closeItem.integrate(txn, 0)
-			left = closeItem
-			origin = &ID{Client: closeItem.ID.Client, Clock: closeItem.ID.Clock}
-			originRight = nil
-			clock = txn.doc.store.NextClock(txn.doc.clientID)
-		}
-	}
+	t.insertText(txn, t.findTextPos(txn, index), NewContentEmbed(embed), attrs, true)
 }
 
 // Delete removes length characters starting at logical position index.
@@ -846,20 +590,20 @@ func (t *abstractType) applyFormatAtPos(txn *Transaction, pos *itemTextPos, leng
 
 	remaining := length
 	for pos.right != nil &&
-		(remaining > 0 || (len(negated) > 0 && (pos.right.Deleted || isContentFormat(pos.right)))) {
+		(remaining > 0 || (negated.len() > 0 && (pos.right.Deleted || isContentFormat(pos.right)))) {
 		if !pos.right.Deleted {
 			if cf, ok := pos.right.Content.(*ContentFormat); ok {
 				if _, touched := attrs[cf.Key]; touched {
 					if attrEqual(attrs[cf.Key], cf.Val) {
 						// Past this marker the value already matches the target.
-						delete(negated, cf.Key)
+						negated.del(cf.Key)
 					} else {
 						if remaining == 0 {
 							// Don't extend the restore set past the range.
 							break
 						}
 						// This value follows the range — restore it afterwards.
-						negated[cf.Key] = cf.Val
+						negated.set(cf.Key, cf.Val)
 					}
 					pos.right.delete(txn)
 				}
@@ -876,7 +620,7 @@ func (t *abstractType) applyFormatAtPos(txn *Transaction, pos *itemTextPos, leng
 		pos.forward()
 	}
 
-	t.insertNegatedAttributes(txn, pos, negated, keys)
+	t.insertNegatedAttributes(txn, pos, negated)
 }
 
 // isContentFormat reports whether item carries a ContentFormat marker.
@@ -895,6 +639,62 @@ func attrEqual(a, b any) bool {
 	return reflect.DeepEqual(a, b)
 }
 
+// attrState is an attribute map that iterates in insertion order, like the JS
+// Maps Yjs keeps a cursor's current and negated attributes in: the order
+// decides which marker each attribute gets, so it is observable.
+type attrState struct {
+	keys []string
+	vals map[string]any
+}
+
+func (s *attrState) len() int { return len(s.keys) }
+
+func (s *attrState) get(key string) (any, bool) {
+	v, ok := s.vals[key]
+	return v, ok
+}
+
+// set keeps an existing key's position, as Map.set does.
+func (s *attrState) set(key string, val any) {
+	if s.vals == nil {
+		s.vals = make(map[string]any)
+	}
+	if _, ok := s.vals[key]; !ok {
+		s.keys = append(s.keys, key)
+	}
+	s.vals[key] = val
+}
+
+func (s *attrState) del(key string) {
+	if _, ok := s.vals[key]; !ok {
+		return
+	}
+	delete(s.vals, key)
+	for i, k := range s.keys {
+		if k == key {
+			s.keys = append(s.keys[:i], s.keys[i+1:]...)
+			return
+		}
+	}
+}
+
+func (s *attrState) clone() attrState {
+	c := attrState{keys: slices.Clone(s.keys)}
+	if len(s.vals) > 0 {
+		c.vals = maps.Clone(s.vals)
+	}
+	return c
+}
+
+// apply passes a live marker: a nil value clears the key.
+func (s *attrState) apply(cf *ContentFormat) {
+	if cf.Val == nil {
+		s.del(cf.Key)
+	} else {
+		s.set(cf.Key, cf.Val)
+	}
+}
+
 // itemTextPos is a cursor into a YText's item list, mirroring Yjs JS's
 // ItemTextListPosition. cur holds the formatting state in effect at the cursor
 // (i.e. just before right). It backs the Yjs-faithful formatText algorithm.
@@ -902,7 +702,7 @@ type itemTextPos struct {
 	left  *Item
 	right *Item
 	index int
-	cur   Attributes
+	cur   attrState
 }
 
 // forward advances the cursor one item rightward, updating cur when passing a
@@ -913,7 +713,7 @@ func (p *itemTextPos) forward() {
 	}
 	if cf, ok := p.right.Content.(*ContentFormat); ok {
 		if !p.right.Deleted {
-			updateAttr(p.cur, cf)
+			p.cur.apply(cf)
 		}
 	} else if !p.right.Deleted {
 		p.index += p.right.Content.Len()
@@ -935,7 +735,7 @@ func (p *itemTextPos) advance(txn *Transaction, n int) {
 	for p.right != nil && count > 0 {
 		if cf, ok := p.right.Content.(*ContentFormat); ok {
 			if !p.right.Deleted {
-				updateAttr(p.cur, cf)
+				p.cur.apply(cf)
 			}
 		} else if !p.right.Deleted {
 			itemLen := p.right.Content.Len()
@@ -971,21 +771,88 @@ func updateAttr(attrs Attributes, cf *ContentFormat) {
 // is the live neighbour from leftNeighbourAt (nil = document head); the returned
 // anchor is the last adjacent tombstone (or the original left when none).
 //
-// Only deleted items are skipped — not live ContentFormat markers. Yjs's full
-// minimizeAttributeChanges also skips redundant matching markers, but that
-// affects only concurrent *formatted*-text edits (not exercised here) and would
-// entangle the attribute-diff logic; the tombstone skip alone is what the
-// convergence bug requires.
-func (t *abstractType) skipDeletedForTextAnchor(left *Item) *Item {
+// In formatted text it also skips live markers that restate the attributes in
+// effect at left, as minimizeAttributeChanges does with an inheriting insert's
+// attributes, and then returns those attributes (nil when it needed none).
+// They come from attrsAfter, so only the first keystroke after a format change
+// next to a marker walks the text.
+func (t *abstractType) skipDeletedForTextAnchor(left *Item) (*Item, *attrState) {
+	anchor := left
+	var attrs *attrState
 	next := t.start
 	if left != nil {
 		next = left.Right
 	}
-	for next != nil && next.Deleted {
+	for next != nil {
+		if !next.Deleted {
+			if !t.hasFormatting {
+				break
+			}
+			cf, ok := next.Content.(*ContentFormat)
+			if !ok {
+				break
+			}
+			if attrs == nil {
+				s := t.attrsAfter(anchor)
+				attrs = &s
+			}
+			if v, _ := attrs.get(cf.Key); !attrEqual(v, cf.Val) {
+				break
+			}
+		}
 		left = next
 		next = next.Right
 	}
-	return left
+	return left, attrs
+}
+
+// attrsAfterCache holds the attributes in effect just after the live
+// countable item containing id, as of format generation gen. No marker lies
+// inside an item, so a split or merge of that item leaves them unchanged.
+type attrsAfterCache struct {
+	id    ID
+	gen   uint64
+	ok    bool
+	attrs attrState
+}
+
+// cachedAttrsAfter returns a copy of the attributes in effect just after item,
+// a live countable item, when the cache holds them.
+func (t *abstractType) cachedAttrsAfter(item *Item) (attrState, bool) {
+	c := &t.attrCache
+	if item == nil || !c.ok || c.gen != t.fmtGen || c.id.Client != item.ID.Client ||
+		c.id.Clock < item.ID.Clock || c.id.Clock >= item.ID.Clock+uint64(item.Content.Len()) {
+		return attrState{}, false
+	}
+	return c.attrs.clone(), true
+}
+
+// cacheAttrsAfter records attrs, which the caller no longer mutates, as the
+// attributes in effect just after item, a live countable item. Cold texts
+// keep no cache, so they stay a cache-free oracle.
+func (t *abstractType) cacheAttrsAfter(item *Item, attrs attrState) {
+	if !t.disableMarkers {
+		t.attrCache = attrsAfterCache{id: item.ID, gen: t.fmtGen, ok: true, attrs: attrs}
+	}
+}
+
+// attrsAfter returns the attributes in effect just after item, a live
+// countable item or nil for the start, walking from the start on a cache miss.
+func (t *abstractType) attrsAfter(item *Item) attrState {
+	if item == nil {
+		return attrState{}
+	}
+	if s, ok := t.cachedAttrsAfter(item); ok {
+		return s
+	}
+	var s attrState
+	for it := t.start; it != nil && it != item; it = it.Right {
+		if cf, ok := it.Content.(*ContentFormat); ok && !it.Deleted {
+			s.apply(cf)
+		}
+	}
+	t.cacheAttrsAfter(item, s.clone())
+	return s
 }
 
 // findTextPos returns a cursor at logical position index, splitting the
@@ -1006,7 +873,7 @@ func (t *abstractType) findTextPos(txn *Transaction, index int) *itemTextPos {
 	// runs its loop for count<=0 and returns right=t.start unconditionally).
 	if !t.disableMarkers && !t.hasFormatting {
 		if index <= 0 {
-			return &itemTextPos{right: t.start, cur: make(Attributes)}
+			return &itemTextPos{right: t.start}
 		}
 		left, offset := t.leftNeighbourAt(index)
 		if offset > 0 {
@@ -1016,7 +883,7 @@ func (t *abstractType) findTextPos(txn *Transaction, index int) *itemTextPos {
 		if pidx > t.length {
 			pidx = t.length
 		}
-		pos := &itemTextPos{left: left, index: pidx, cur: make(Attributes)}
+		pos := &itemTextPos{left: left, index: pidx}
 		if left != nil {
 			pos.right = left.Right
 		} else {
@@ -1024,7 +891,17 @@ func (t *abstractType) findTextPos(txn *Transaction, index int) *itemTextPos {
 		}
 		return pos
 	}
-	pos := &itemTextPos{right: t.start, cur: make(Attributes)}
+	// A cached state just after the item ending at index saves the walk.
+	if index > 0 && index <= t.length && !t.disableMarkers && t.attrCache.ok && t.attrCache.gen == t.fmtGen {
+		left, offset := t.leftNeighbourAt(index)
+		if cur, ok := t.cachedAttrsAfter(left); ok {
+			if offset > 0 {
+				splitItem(txn, left, offset)
+			}
+			return &itemTextPos{left: left, right: left.Right, index: index, cur: cur}
+		}
+	}
+	pos := &itemTextPos{right: t.start}
 	pos.advance(txn, index)
 	return pos
 }
@@ -1067,13 +944,13 @@ func minimizeAttributeChanges(pos *itemTextPos, attrs Attributes) {
 // state at the cursor, returning the negated map of values to restore after the
 // range (a key present with a nil value means "restore to no formatting").
 // Mirrors Yjs insertAttributes.
-func (t *abstractType) insertAttributes(txn *Transaction, pos *itemTextPos, keys []string, attrs Attributes) Attributes {
-	negated := make(Attributes)
+func (t *abstractType) insertAttributes(txn *Transaction, pos *itemTextPos, keys []string, attrs Attributes) *attrState {
+	negated := &attrState{}
 	for _, key := range keys {
 		val := attrs[key]
-		curVal := pos.cur[key] // nil when absent
+		curVal, _ := pos.cur.get(key) // nil when absent
 		if !attrEqual(curVal, val) {
-			negated[key] = curVal
+			negated.set(key, curVal)
 			t.insertFormatAt(txn, pos, key, val)
 		}
 	}
@@ -1083,27 +960,80 @@ func (t *abstractType) insertAttributes(txn *Transaction, pos *itemTextPos, keys
 // insertNegatedAttributes restores the negated values at the cursor. It first
 // skips over deleted items and existing markers that already provide a negated
 // value (dropping those keys), then inserts a marker for each remaining negated
-// key. Mirrors Yjs insertNegatedAttributes.
-func (t *abstractType) insertNegatedAttributes(txn *Transaction, pos *itemTextPos, negated Attributes, keys []string) {
+// key in negated's order. Mirrors Yjs insertNegatedAttributes.
+func (t *abstractType) insertNegatedAttributes(txn *Transaction, pos *itemTextPos, negated *attrState) {
 	for pos.right != nil {
 		if pos.right.Deleted {
 			pos.forward()
 			continue
 		}
 		if cf, ok := pos.right.Content.(*ContentFormat); ok {
-			if v, has := negated[cf.Key]; has && attrEqual(v, cf.Val) {
-				delete(negated, cf.Key)
+			if v, has := negated.get(cf.Key); has && attrEqual(v, cf.Val) {
+				negated.del(cf.Key)
 				pos.forward()
 				continue
 			}
 		}
 		break
 	}
-	for _, key := range keys {
-		if v, has := negated[key]; has {
-			t.insertFormatAt(txn, pos, key, v)
+	for _, key := range negated.keys {
+		v, _ := negated.get(key)
+		t.insertFormatAt(txn, pos, key, v)
+	}
+}
+
+// insertText inserts content at pos carrying exactly attrs, then advances pos
+// past it. Mirrors Yjs insertText: attributes in effect at pos that attrs does
+// not name are cleared, opening markers precede the content and closing
+// markers restore the surrounding formatting after it. With cache, it leaves
+// the attributes just after content cached for a following insert there.
+func (t *abstractType) insertText(txn *Transaction, pos *itemTextPos, content Content, attrs Attributes, cache bool) {
+	// Every key in effect at pos joins attrs as a clear (a missing key reads
+	// as nil below), after the caller's keys and in the order it took effect,
+	// as in Yjs. The caller's keys are sorted: a Go map has no insertion order.
+	keys := make([]string, 0, len(attrs)+pos.cur.len())
+	for k := range attrs {
+		keys = append(keys, k)
+	}
+	sort.Strings(keys)
+	for _, k := range pos.cur.keys {
+		if _, ok := attrs[k]; !ok {
+			keys = append(keys, k)
 		}
 	}
+
+	minimizeAttributeChanges(pos, attrs)
+	negated := t.insertAttributes(txn, pos, keys, attrs)
+
+	origin, _ := itemOrigins(pos.left, t)
+	var originRight *ID
+	if pos.right != nil {
+		id := pos.right.ID
+		originRight = &id
+	}
+	item := &Item{
+		ID:          ID{Client: txn.doc.clientID, Clock: txn.doc.store.NextClock(txn.doc.clientID)},
+		Origin:      origin,
+		OriginRight: originRight,
+		Left:        pos.left,
+		Parent:      t,
+		Content:     content,
+	}
+	if pos.index > 0 {
+		t.insertHint = pos.index
+	}
+	item.integrate(txn, 0)
+	pos.right = item
+	pos.forward()
+	var after attrState
+	if cache {
+		after = pos.cur.clone()
+	}
+
+	t.insertNegatedAttributes(txn, pos, negated)
+	if cache {
+		t.cacheAttrsAfter(item, after) // the closing markers lie after item
+	}
 }
 
 // itemOrigins returns the origin and originRight IDs for a new item to be
@@ -1324,7 +1254,7 @@ func (txt *YText) ApplyDelta(txn *Transaction, delta []Delta) {
 	// pos starts at index 0 — equivalent to t.findTextPos(txn, 0), just
 	// without that call's marker-lookup machinery for a position we already
 	// know statically.
-	pos := &itemTextPos{right: t.start, cur: make(Attributes)}
+	pos := &itemTextPos{right: t.start}
 	for _, d := range delta {
 		switch d.Op {
 		case DeltaOpInsert:
@@ -1343,156 +1273,18 @@ func (txt *YText) ApplyDelta(txn *Transaction, delta []Delta) {
 	}
 }
 
-// applyDeltaInsert inserts text, or any other value as an embed (Yjs
-// applyDelta parity), at the cursor pos, mirroring YText.Insert's
-// item construction (attribute open/close markers, tombstone-skipping
-// anchor) exactly — but sourcing the "current attributes" diff input from
-// pos.cur (already tracked incrementally by the cursor) instead of a fresh
-// currentAttributesAt walk from t.start. This is safe because the opening
-// markers this function inserts are always paired with closing markers that
-// restore the exact pre-insert value (or absence) for each touched key, so
-// the net effect on the ambient format state — and therefore on pos.cur — is
-// zero: leaving pos.cur untouched here is equivalent to (and cheaper than)
-// walking it past the new markers. Advances pos past the inserted run.
+// applyDeltaInsert inserts text, or any other value as an embed, at the
+// cursor pos and advances pos past it. As in Yjs applyDelta, the insert
+// carries exactly the op's attributes: nil clears every attribute in effect.
 func (t *abstractType) applyDeltaInsert(txn *Transaction, pos *itemTextPos, ins any, attrs Attributes) {
-	var content Content
-	n := 1
 	if text, ok := ins.(string); ok {
 		if text == "" {
 			return
 		}
-		content, n = NewContentString(text), utf16Len(text)
-	} else {
-		content = NewContentEmbed(ins)
-	}
-
-	// Anchor after any adjacent tombstones (Yjs text-insert parity, #160),
-	// same as YText.Insert. Resync pos.right so the cursor invariant
-	// (right == left.Right, or t.start when left is nil) holds afterward.
-	left := t.skipDeletedForTextAnchor(pos.left)
-	pos.left = left
-	if left != nil {
-		pos.right = left.Right
-	} else {
-		pos.right = t.start
-	}
-
-	type diffEntry struct {
-		key    string
-		newVal any
-		oldVal any
-		hadKey bool
-	}
-	var diff []diffEntry
-	if len(attrs) > 0 {
-		keys := make([]string, 0, len(attrs))
-		for k := range attrs {
-			keys = append(keys, k)
-		}
-		sort.Strings(keys)
-		for _, k := range keys {
-			newVal := attrs[k]
-			oldVal, hadKey := pos.cur[k]
-			if !hadKey && newVal == nil {
-				continue
-			}
-			if hadKey && reflect.DeepEqual(oldVal, newVal) {
-				continue
-			}
-			diff = append(diff, diffEntry{key: k, newVal: newVal, oldVal: oldVal, hadKey: hadKey})
-		}
-	}
-
-	var origin *ID
-	var originRight *ID
-	if left != nil {
-		end := left.ID.Clock + uint64(left.Content.Len()) - 1
-		origin = &ID{Client: left.ID.Client, Clock: end}
-		if left.Right != nil {
-			id := left.Right.ID
-			originRight = &id
-		}
-	} else if t.start != nil {
-		id := t.start.ID
-		originRight = &id
-	}
-
-	clock := txn.doc.store.NextClock(txn.doc.clientID)
-
-	for _, d := range diff {
-		fmtItem := &Item{
-			ID:          ID{Client: txn.doc.clientID, Clock: clock},
-			Origin:      origin,
-			OriginRight: originRight,
-			Left:        left,
-			Parent:      t,
-			Content:     NewContentFormat(d.key, d.newVal),
-		}
-		fmtItem.integrate(txn, 0)
-		left = fmtItem
-		origin = &ID{Client: fmtItem.ID.Client, Clock: fmtItem.ID.Clock}
-		originRight = nil
-		clock = txn.doc.store.NextClock(txn.doc.clientID)
-	}
-
-	item := &Item{
-		ID:          ID{Client: txn.doc.clientID, Clock: clock},
-		Origin:      origin,
-		OriginRight: originRight,
-		Left:        left,
-		Parent:      t,
-		Content:     content,
-	}
-	if pos.index > 0 {
-		t.insertHint = pos.index
-	}
-	item.integrate(txn, 0)
-	// Always advance the anchor past the just-inserted item — regardless of
-	// whether it carried its own attributes (diff non-empty) — so the cursor
-	// invariant (pos.left/pos.right bracket the position immediately after
-	// this insert) holds for whatever op comes next. Previously this was
-	// only done inside the `len(diff) > 0` branch below (as part of setting
-	// up the closing-marker chain's origin), which left pos stale after a
-	// plain attribute-less insert: the following op would re-anchor at the
-	// PRE-insert position and could integrate out of order (#181 follow-up).
-	left = item
-
-	if len(diff) > 0 {
-		origin = &ID{
-			Client: item.ID.Client,
-			Clock:  item.ID.Clock + uint64(item.Content.Len()) - 1,
-		}
-		if left.Right != nil {
-			rid := left.Right.ID
-			originRight = &rid
-		} else {
-			originRight = nil
-		}
-		clock = txn.doc.store.NextClock(txn.doc.clientID)
-
-		for _, d := range diff {
-			var revertVal any
-			if d.hadKey {
-				revertVal = d.oldVal
-			}
-			closeItem := &Item{
-				ID:          ID{Client: txn.doc.clientID, Clock: clock},
-				Origin:      origin,
-				OriginRight: originRight,
-				Left:        left,
-				Parent:      t,
-				Content:     NewContentFormat(d.key, revertVal),
-			}
-			closeItem.integrate(txn, 0)
-			left = closeItem
-			origin = &ID{Client: closeItem.ID.Client, Clock: closeItem.ID.Clock}
-			originRight = nil
-			clock = txn.doc.store.NextClock(txn.doc.clientID)
-		}
+		t.insertText(txn, pos, NewContentString(text), attrs, false)
+		return
 	}
-
-	pos.left = left
-	pos.index += n
+	t.insertText(txn, pos, NewContentEmbed(ins), attrs, false)
 }
 
 // applyDeltaDelete deletes length countable units starting at the cursor pos,
@@ -1515,7 +1307,7 @@ func (t *abstractType) applyDeltaDelete(txn *Transaction, pos *itemTextPos, leng
 		item := pos.right
 		if !item.Deleted {
 			if cf, ok := item.Content.(*ContentFormat); ok {
-				updateAttr(pos.cur, cf)
+				pos.cur.apply(cf)
 			} else if item.Content.IsCountable() {
 				n := item.Content.Len()
 				if n <= length {
diff --git a/crdt/ytext_format_cleanup.go b/crdt/ytext_format_cleanup.go
new file mode 100644
index 0000000..469414f
--- /dev/null
+++ b/crdt/ytext_format_cleanup.go
@@ -0,0 +1,342 @@
+package crdt
+
+import (
+	"context"
+	"maps"
+	"reflect"
+	"slices"
+	"sort"
+
+	"github.com/reearth/ygo/encoding"
+)
+
+// cleanupTestHook, when set by a test, runs after every cleanup's deletions.
+var cleanupTestHook func()
+
+// needsFormattingCleanup reports whether a committed remote transaction
+// changed a text with cleanFormatting set, which is when Yjs's YText observer
+// sets _needFormattingCleanup; a root placeholder has no such observer.
+func needsFormattingCleanup(txn *Transaction) bool {
+	if txn.Local {
+		return false
+	}
+	for t := range txn.changed {
+		if _, raw := t.owner.(*rawType); raw {
+			continue
+		}
+		if t.cleanFormatting && (t.item == nil || !t.item.Deleted) {
+			return true
+		}
+	}
+	return false
+}
+
+// changedText reports whether txn changed a text, which an observer could
+// still give its first marker.
+func changedText(txn *Transaction) bool {
+	for t := range txn.changed {
+		switch t.owner.(type) {
+		case *YText, *YXmlText:
+			return true
+		}
+	}
+	return false
+}
+
+// afterRemoteObservers finishes a remote transaction once its observers have
+// fired: it runs the format cleanup, GCs the transaction, and fires the
+// cleanup's observers. A panicking cleanup still emits what it deleted, then
+// re-panics.
+func (d *Doc) afterRemoteObservers(remote *Transaction) {
+	var phase2 func()
+	var panicked any
+	func() {
+		d.mu.Lock()
+		defer d.mu.Unlock()
+		defer func() {
+			if p := recover(); p != nil {
+				panicked = p
+			}
+		}()
+		if remote.formatCleanup {
+			phase2, panicked = d.formattingCleanupLocked(remote)
+		}
+		if d.gc && d.undoManagerCount == 0 {
+			gcTxnDeleteSet(d, remote)
+		}
+	}()
+	if phase2 != nil {
+		phase2()
+	}
+	if panicked != nil {
+		panic(panicked)
+	}
+}
+
+// formattingCleanupLocked runs Yjs's cleanupYTextAfterTransaction for the
+// remote transaction remote in a new local transaction with a nil origin, as
+// Yjs does, and returns that transaction's observer phase and any panic the
+// cleanup raised. A cleanup that deleted nothing fires only the
+// after-transaction observers, as Yjs emits no update without content. Like
+// a panicking Transact, a panicking cleanup still emits the deletions it
+// made. It must run under d.mu before remote's deleted content is GC'd.
+func (d *Doc) formattingCleanupLocked(remote *Transaction) (phase2 func(), panicked any) {
+	txn := &Transaction{
+		doc:         d,
+		Local:       true,
+		deleteSet:   newOrderedDeleteSet(),
+		beforeState: d.store.StateVector(),
+		changed:     make(map[*abstractType]map[string]struct{}, 1),
+		ctx:         context.Background(),
+	}
+	func() {
+		defer func() { panicked = recover() }()
+		cleanupYTextAfterTransaction(remote, txn)
+		if cleanupTestHook != nil {
+			cleanupTestHook()
+		}
+	}()
+	txn.afterState = d.store.StateVector()
+	txn.done = true
+	if len(txn.changed) == 0 {
+		return afterTxnPhase(d, txn), panicked
+	}
+	func() {
+		if panicked != nil {
+			defer func() { _ = recover() }()
+		}
+		phase2 = buildPhase2(d, txn)
+	}()
+	if d.gc && d.undoManagerCount == 0 {
+		gcTxnDeleteSet(d, txn)
+	}
+	return phase2, panicked
+}
+
+// afterTxnPhase fires only d's after-transaction observers for txn.
+func afterTxnPhase(d *Doc, txn *Transaction) func() {
+	if len(d.onAfterTxn) == 0 {
+		return nil
+	}
+	fns := make([]func(*Transaction), len(d.onAfterTxn))
+	for i, s := range d.onAfterTxn {
+		fns[i] = s.fn
+	}
+	return func() {
+		for _, fn := range fns {
+			fn(txn)
+		}
+	}
+}
+
+// cleanupYTextAfterTransaction deletes the format markers remote left
+// redundant, in txn. Mirrors Yjs cleanupYTextAfterTransaction: a text that
+// gained a live marker gets the full cleanup, any other formatted text the
+// contextless cleanup around each deleted item.
+func cleanupYTextAfterTransaction(remote, txn *Transaction) {
+	store := txn.doc.store
+	var full []*abstractType
+	needFull := map[*abstractType]bool{}
+	addFull := func(t *abstractType) {
+		if !needFull[t] {
+			needFull[t] = true
+			full = append(full, t)
+		}
+	}
+	for _, client := range sortedStateClients(remote.afterState) {
+		before, after := remote.beforeState.Clock(client), remote.afterState.Clock(client)
+		storeRange(store, client, before, after, func(it *Item) {
+			if !it.Deleted && isContentFormat(it) && it.Parent != nil {
+				addFull(it.Parent)
+			}
+		})
+	}
+	// Visit deletions as Yjs does: clients in first-deletion order, each
+	// client's ranges sorted and merged. Each gap is cleaned once: cleaning
+	// it again from another of its items deletes nothing.
+	cleaned := map[*Item]bool{}
+	ds := remote.deleteSet
+	for _, client := range ds.orderedClients() {
+		sorted := DeleteSet{clients: map[ClientID][]DeleteRange{client: slices.Clone(ds.clients[client])}}
+		sorted.sortAndCompact(client)
+		for _, r := range sorted.clients[client] {
+			storeRange(store, client, r.Clock, r.Clock+r.Len, func(it *Item) {
+				p := it.Parent
+				if p == nil || !p.cleanFormatting || needFull[p] {
+					return
+				}
+				if isContentFormat(it) {
+					addFull(p)
+				} else if !cleaned[it] {
+					cleanupContextlessFormattingGap(txn, it, cleaned)
+				}
+			})
+		}
+	}
+	for _, t := range full {
+		cleanupYTextFormatting(txn, t)
+	}
+}
+
+func sortedStateClients(sv StateVector) []ClientID {
+	out := make([]ClientID, 0, len(sv))
+	for c := range sv {
+		out = append(out, c)
+	}
+	sort.Slice(out, func(i, j int) bool { return out[i] < out[j] })
+	return out
+}
+
+// storeRange calls fn for every stored item of client overlapping clocks
+// [from, to).
+func storeRange(store *StructStore, client ClientID, from, to uint64, fn func(*Item)) {
+	items := store.clients[client]
+	i := sort.Search(len(items), func(i int) bool { return items[i].ID.Clock > from }) - 1
+	if i < 0 {
+		i = 0
+	}
+	for ; i < len(items) && items[i].ID.Clock < to; i++ {
+		if it := items[i]; it.ID.Clock+uint64(it.Content.Len()) > from {
+			fn(it)
+		}
+	}
+}
+
+// cleanupContextlessFormattingGap keeps only the last live marker per key in
+// the run of deleted and non-countable items around item, adding the run's
+// items to cleaned. Mirrors Yjs.
+func cleanupContextlessFormattingGap(txn *Transaction, item *Item, cleaned map[*Item]bool) {
+	for item != nil && item.Right != nil && (item.Right.Deleted || !item.Right.Content.IsCountable()) {
+		item = item.Right
+	}
+	seen := map[string]bool{}
+	for item != nil && (item.Deleted || !item.Content.IsCountable()) {
+		cleaned[item] = true
+		if cf, ok := item.Content.(*ContentFormat); ok && !item.Deleted {
+			if seen[cf.Key] {
+				item.delete(txn)
+			} else {
+				seen[cf.Key] = true
+			}
+		}
+		item = item.Left
+	}
+}
+
+// cleanupYTextFormatting is Yjs's cleanupYTextFormatting: it runs
+// cleanupFormattingGap from each live content item, which in Yjs only ever
+// cleans the markers before the first one.
+func cleanupYTextFormatting(txn *Transaction, t *abstractType) {
+	start := t.start
+	startAttrs := fmtAttrs{}
+	cur := fmtAttrs{}
+	for end := t.start; end != nil; end = end.Right {
+		if end.Deleted {
+			continue
+		}
+		if cf, ok := end.Content.(*ContentFormat); ok {
+			cur.update(cf)
+			continue
+		}
+		cleanupFormattingGap(txn, start, end, startAttrs, cur)
+		startAttrs = maps.Clone(cur)
+		start = end
+	}
+}
+
+// fmtAttrs maps each attribute to the marker that set it, so values keep
+// the identity Yjs's === sees.
+type fmtAttrs map[string]*ContentFormat
+
+func (a fmtAttrs) update(cf *ContentFormat) {
+	if cf.Val == nil {
+		delete(a, cf.Key)
+	} else {
+		a[cf.Key] = cf
+	}
+}
+
+// cleanupFormattingGap deletes the markers between start and the next live
+// content item that are overwritten within the gap or restate startAttrs,
+// adjusting curAttrs for markers before curr. Mirrors Yjs.
+func cleanupFormattingGap(txn *Transaction, start, curr *Item, startAttrs, curAttrs fmtAttrs) {
+	end := start
+	endFormats := map[string]*ContentFormat{}
+	for end != nil && (!end.Content.IsCountable() || end.Deleted) {
+		if cf, ok := end.Content.(*ContentFormat); ok && !end.Deleted {
+			endFormats[cf.Key] = cf
+		}
+		end = end.Right
+	}
+	reachedCurr := false
+	for ; start != end; start = start.Right {
+		if curr == start {
+			reachedCurr = true
+		}
+		cf, ok := start.Content.(*ContentFormat)
+		if !ok || start.Deleted {
+			continue
+		}
+		startCF := startAttrs[cf.Key]
+		if endFormats[cf.Key] != cf || jsIdentical(startCF, cf) {
+			start.delete(txn)
+			if !reachedCurr && jsIdentical(curAttrs[cf.Key], cf) && !jsIdentical(startCF, cf) {
+				if startCF == nil {
+					delete(curAttrs, cf.Key)
+				} else {
+					curAttrs[cf.Key] = startCF
+				}
+			}
+		}
+		if !reachedCurr && !start.Deleted {
+			curAttrs.update(cf)
+		}
+	}
+}
+
+// jsIdentical is JavaScript's === on two markers' values, a nil marker
+// standing for an absent attribute (null). Scalars compare by value; a
+// composite value is identical only to itself, as each decoded Yjs marker
+// holds its own object.
+func jsIdentical(a, b *ContentFormat) bool {
+	if a == b {
+		return true
+	}
+	var av, bv any
+	if a != nil {
+		av = a.Val
+	}
+	if b != nil {
+		bv = b.Val
+	}
+	if av == nil || bv == nil {
+		return av == nil && bv == nil
+	}
+	_, aBig := av.(encoding.BigInt)
+	_, bBig := bv.(encoding.BigInt)
+	if aBig || bBig {
+		return av == bv
+	}
+	va, vb := reflect.ValueOf(av), reflect.ValueOf(bv)
+	if fa, ok := jsNumber(va); ok {
+		fb, ok := jsNumber(vb)
+		return ok && fa == fb
+	}
+	switch va.Kind() {
+	case reflect.String, reflect.Bool:
+		return va.Type() == vb.Type() && av == bv
+	}
+	return false
+}
+
+func jsNumber(v reflect.Value) (float64, bool) {
+	switch {
+	case v.CanInt():
+		return float64(v.Int()), true
+	case v.CanUint():
+		return float64(v.Uint()), true
+	case v.CanFloat():
+		return v.Float(), true
+	}
+	return 0, false
+}
UPSTREAM_PATCH

package restoretests_test

// Hidden tests for the "Restore soft-deleted records" task.
// Each test maps to one requirement (R1..R10) in the task spec.

import (
	"errors"
	"fmt"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/dataorigin/strata"
	"github.com/dataorigin/strata/driver/sqlite"
	"github.com/dataorigin/strata/sqlexpr"
)

type rsUser struct {
	ID        uint
	Name      string
	Age       int
	UpdatedAt time.Time
	DeletedAt strata.Tombstone
	Pets      []rsPet   `strata:"foreignKey:OwnerID"`
	Account   rsAccount `strata:"foreignKey:OwnerID"`
}

type rsPet struct {
	ID        uint
	OwnerID   uint
	Name      string
	DeletedAt strata.Tombstone
}

type rsAccount struct {
	ID        uint
	OwnerID   uint
	Number    string
	DeletedAt strata.Tombstone
}

// rsPlain has no soft delete column
type rsPlain struct {
	ID   uint
	Name string
}

// rsHooked records which hooks ran
type rsHooked struct {
	ID        uint
	Name      string
	DeletedAt strata.Tombstone

	FailBefore bool     `strata:"-"`
	FailAfter  bool     `strata:"-"`
	Calls      []string `strata:"-"`
}

func (h *rsHooked) BeforeRestore(tx *strata.Engine) error {
	h.Calls = append(h.Calls, "BeforeRestore")
	if h.FailBefore {
		return errors.New("before restore refused")
	}
	return nil
}

func (h *rsHooked) AfterRestore(tx *strata.Engine) error {
	h.Calls = append(h.Calls, "AfterRestore")
	if h.FailAfter {
		return errors.New("after restore refused")
	}
	return nil
}

func (h *rsHooked) BeforeSave(tx *strata.Engine) error {
	h.Calls = append(h.Calls, "BeforeSave")
	return nil
}
func (h *rsHooked) BeforeUpdate(tx *strata.Engine) error {
	h.Calls = append(h.Calls, "BeforeUpdate")
	return nil
}
func (h *rsHooked) AfterUpdate(tx *strata.Engine) error {
	h.Calls = append(h.Calls, "AfterUpdate")
	return nil
}
func (h *rsHooked) AfterSave(tx *strata.Engine) error {
	h.Calls = append(h.Calls, "AfterSave")
	return nil
}

func rsOpen(t *testing.T) *strata.Engine {
	t.Helper()
	dsn := fmt.Sprintf("file:%s?mode=memory&cache=shared", strings.ReplaceAll(t.Name(), "/", "_"))
	db, err := strata.Open(sqlite.Open(dsn), &strata.Config{})
	if err != nil {
		t.Fatalf("open db: %v", err)
	}
	if err := db.SyncSchema(&rsUser{}, &rsPet{}, &rsAccount{}, &rsPlain{}, &rsHooked{}); err != nil {
		t.Fatalf("migrate: %v", err)
	}
	return db
}

func rsAlive(t *testing.T, db *strata.Engine, model interface{}, id uint) bool {
	t.Helper()
	var n int64
	if err := db.Entity(model).Filter("id = ?", id).Count(&n).Error; err != nil {
		t.Fatalf("count: %v", err)
	}
	return n == 1
}

// R1: restoring a single soft-deleted record by primary key
func TestRestoreSingleRecord(t *testing.T) {
	db := rsOpen(t)
	u := rsUser{Name: "r1", Age: 30}
	db.Put(&u)
	db.Erase(&u)
	if rsAlive(t, db, &rsUser{}, u.ID) {
		t.Fatalf("setup: record should be soft deleted")
	}

	res := db.Restore(&u)
	if res.Error != nil {
		t.Fatalf("Restore returned error: %v", res.Error)
	}
	if res.RowsAffected != 1 {
		t.Errorf("RowsAffected = %d, want 1", res.RowsAffected)
	}
	if !rsAlive(t, db, &rsUser{}, u.ID) {
		t.Errorf("record not visible to normal queries after Restore")
	}
	if u.DeletedAt.Valid {
		t.Errorf("in-memory DeletedAt still set after Restore: %v", u.DeletedAt)
	}
}

// R2: only rows that are currently soft deleted are touched
func TestRestoreOnlyAffectsDeletedRows(t *testing.T) {
	db := rsOpen(t)
	a := rsUser{Name: "r2", Age: 1}
	b := rsUser{Name: "r2", Age: 2}
	db.Put(&a)
	db.Put(&b)
	db.Erase(&a)

	res := db.Restore(&rsUser{}, "name = ?", "r2")
	if res.Error != nil {
		t.Fatalf("Restore returned error: %v", res.Error)
	}
	if res.RowsAffected != 1 {
		t.Errorf("RowsAffected = %d, want 1 (live rows must not be counted or rewritten)", res.RowsAffected)
	}
	if !rsAlive(t, db, &rsUser{}, a.ID) || !rsAlive(t, db, &rsUser{}, b.ID) {
		t.Errorf("both rows should be live after Restore")
	}
}

// R3: slices, inline conditions and chained Filter all select what to restore
func TestRestoreTargeting(t *testing.T) {
	db := rsOpen(t)
	users := []rsUser{{Name: "s1", Age: 10}, {Name: "s2", Age: 20}, {Name: "s3", Age: 30}}
	db.Put(&users)
	db.Erase(&users)

	// slice of models -> restores exactly those primary keys
	pair := []rsUser{users[0], users[1]}
	if res := db.Restore(&pair); res.Error != nil || res.RowsAffected != 2 {
		t.Fatalf("slice Restore: err=%v rows=%d, want rows=2", res.Error, res.RowsAffected)
	}
	if rsAlive(t, db, &rsUser{}, users[2].ID) {
		t.Errorf("record not in the slice must stay deleted")
	}

	// chained Filter
	db.Erase(&pair)
	if res := db.Filter("age >= ?", 20).Restore(&rsUser{}); res.Error != nil || res.RowsAffected != 2 {
		t.Fatalf("Filter Restore: err=%v rows=%d, want rows=2", res.Error, res.RowsAffected)
	}
	if rsAlive(t, db, &rsUser{}, users[0].ID) {
		t.Errorf("age 10 must stay deleted")
	}
}

// R4: refuses to restore the whole table without conditions, unless AllowGlobalUpdate
func TestRestoreRequiresConditions(t *testing.T) {
	db := rsOpen(t)
	users := []rsUser{{Name: "g1"}, {Name: "g2"}}
	db.Put(&users)
	db.Erase(&users)

	err := db.Restore(&rsUser{}).Error
	if !errors.Is(err, strata.ErrMissingWhereClause) {
		t.Fatalf("Restore without conditions: got %v, want ErrMissingWhereClause", err)
	}
	if rsAlive(t, db, &rsUser{}, users[0].ID) {
		t.Fatalf("nothing should be restored when the call is refused")
	}

	res := db.Scope(&strata.Scope{AllowGlobalUpdate: true}).Restore(&rsUser{})
	if res.Error != nil || res.RowsAffected != 2 {
		t.Errorf("global Restore: err=%v rows=%d, want rows=2", res.Error, res.RowsAffected)
	}
}

// R5: models without a soft delete field return ErrNotSoftDeletable and run no SQL
func TestRestoreNotSoftDeletable(t *testing.T) {
	db := rsOpen(t)
	p := rsPlain{Name: "plain"}
	db.Put(&p)

	res := db.Restore(&p)
	if !errors.Is(res.Error, strata.ErrNotSoftDeletable) {
		t.Fatalf("got %v, want ErrNotSoftDeletable", res.Error)
	}
	stmt := db.Scope(&strata.Scope{DryRun: true}).Restore(&p).Plan
	if stmt.SQL.Len() != 0 {
		t.Errorf("no SQL should be built for a non soft-deletable model, got %q", stmt.SQL.String())
	}
}

// R6: UpdatedAt is refreshed, like any other update
func TestRestoreTouchesUpdatedAt(t *testing.T) {
	db := rsOpen(t)
	fixed := time.Date(2030, 1, 2, 3, 4, 5, 0, time.UTC)
	u := rsUser{Name: "r6"}
	db.Put(&u)
	db.Erase(&u)

	tdb := db.Scope(&strata.Scope{NowFunc: func() time.Time { return fixed }})
	if err := tdb.Restore(&u).Error; err != nil {
		t.Fatalf("Restore: %v", err)
	}
	var got rsUser
	db.FetchOne(&got, u.ID)
	if !got.UpdatedAt.Equal(fixed) {
		t.Errorf("UpdatedAt = %v, want %v", got.UpdatedAt, fixed)
	}
}

// R7: BeforeRestore/AfterRestore run (update/save hooks do not); hook errors abort and roll back
func TestRestoreHooks(t *testing.T) {
	db := rsOpen(t)

	h := rsHooked{Name: "ok"}
	db.Put(&h)
	db.Erase(&h)
	h.Calls = nil
	if err := db.Restore(&h).Error; err != nil {
		t.Fatalf("Restore: %v", err)
	}
	if strings.Join(h.Calls, ",") != "BeforeRestore,AfterRestore" {
		t.Errorf("hook calls = %v, want [BeforeRestore AfterRestore] only", h.Calls)
	}

	before := rsHooked{Name: "fail-before"}
	db.Put(&before)
	db.Erase(&before)
	before.FailBefore = true
	if err := db.Restore(&before).Error; err == nil {
		t.Errorf("BeforeRestore error must be returned")
	}
	if rsAlive(t, db, &rsHooked{}, before.ID) {
		t.Errorf("record restored even though BeforeRestore failed")
	}

	after := rsHooked{Name: "fail-after"}
	db.Put(&after)
	db.Erase(&after)
	after.FailAfter = true
	if err := db.Restore(&after).Error; err == nil {
		t.Errorf("AfterRestore error must be returned")
	}
	if rsAlive(t, db, &rsHooked{}, after.ID) {
		t.Errorf("AfterRestore failed, so the restore must be rolled back")
	}

	skipped := rsHooked{Name: "skip"}
	db.Put(&skipped)
	db.Erase(&skipped)
	skipped.Calls = nil
	if err := db.Scope(&strata.Scope{SkipHooks: true}).Restore(&skipped).Error; err != nil {
		t.Fatalf("Restore with SkipHooks: %v", err)
	}
	if len(skipped.Calls) != 0 {
		t.Errorf("SkipHooks must skip restore hooks, got %v", skipped.Calls)
	}
}

// R8: Select restores has-one / has-many associations; without Select children stay deleted
func TestRestoreAssociations(t *testing.T) {
	db := rsOpen(t)
	u := rsUser{Name: "owner", Pets: []rsPet{{Name: "p1"}, {Name: "p2"}}, Account: rsAccount{Number: "A-1"}}
	db.Put(&u)
	db.Select(sqlexpr.Associations).Erase(&u)

	var n int64
	db.Entity(&rsPet{}).Filter("owner_id = ?", u.ID).Count(&n)
	if n != 0 {
		t.Fatalf("setup: pets should be soft deleted")
	}

	// plain Restore leaves associations alone
	if err := db.Restore(&u).Error; err != nil {
		t.Fatalf("Restore: %v", err)
	}
	db.Entity(&rsPet{}).Filter("owner_id = ?", u.ID).Count(&n)
	if n != 0 {
		t.Errorf("pets restored without being selected")
	}

	// Select one association
	db.Erase(&u)
	if err := db.Select("Pets").Restore(&u).Error; err != nil {
		t.Fatalf("Select(Pets).Restore: %v", err)
	}
	if !rsAlive(t, db, &rsUser{}, u.ID) {
		t.Errorf("parent must be restored too")
	}
	db.Entity(&rsPet{}).Filter("owner_id = ?", u.ID).Count(&n)
	if n != 2 {
		t.Errorf("pets alive = %d, want 2", n)
	}
	db.Entity(&rsAccount{}).Filter("owner_id = ?", u.ID).Count(&n)
	if n != 0 {
		t.Errorf("account restored without being selected")
	}

	// clause.Associations restores the rest
	db.Erase(&u)
	if err := db.Select(sqlexpr.Associations).Restore(&u).Error; err != nil {
		t.Fatalf("Select(Associations).Restore: %v", err)
	}
	db.Entity(&rsAccount{}).Filter("owner_id = ?", u.ID).Count(&n)
	if n != 1 {
		t.Errorf("account alive = %d, want 1", n)
	}
}

// R9: generated SQL sets the column back to its zero value (NULL) and only targets deleted rows
func TestRestoreSQL(t *testing.T) {
	db := rsOpen(t)
	u := rsUser{ID: 7, Name: "dry"}
	stmt := db.Scope(&strata.Scope{DryRun: true}).Restore(&u).Plan
	sql := stmt.SQL.String()

	checks := []string{
		"^UPDATE .rs_users. SET ",
		".deleted_at.=(NULL|\\?)",
		".updated_at.=",
		".deleted_at. IS NOT NULL",
		".id. = ",
	}
	for _, c := range checks {
		if !regexp.MustCompile(c).MatchString(sql) {
			t.Errorf("SQL %q does not match %q", sql, c)
		}
	}
	// if deleted_at is bound as a parameter, the bound value must be NULL
	if regexp.MustCompile(".deleted_at.=\\?").MatchString(sql) {
		idx := strings.Count(sql[:strings.Index(sql, "deleted_at")], "?")
		if idx >= len(stmt.Vars) || stmt.Vars[idx] != nil {
			t.Errorf("deleted_at must be set to NULL, vars=%v", stmt.Vars)
		}
	}
}

// R10: restoring a record that is not deleted is a no-op (no error, 0 rows, UpdatedAt untouched)
func TestRestoreLiveRecordIsNoOp(t *testing.T) {
	db := rsOpen(t)
	u := rsUser{Name: "live"}
	db.Put(&u)
	var before rsUser
	db.FetchOne(&before, u.ID)

	later := before.UpdatedAt.Add(time.Hour)
	res := db.Scope(&strata.Scope{NowFunc: func() time.Time { return later }}).Restore(&u)
	if res.Error != nil {
		t.Fatalf("Restore of a live record returned error: %v", res.Error)
	}
	if res.RowsAffected != 0 {
		t.Errorf("RowsAffected = %d, want 0 for a record that was never deleted", res.RowsAffected)
	}
	var after rsUser
	db.FetchOne(&after, u.ID)
	if !after.UpdatedAt.Equal(before.UpdatedAt) {
		t.Errorf("UpdatedAt changed on a live record: %v -> %v", before.UpdatedAt, after.UpdatedAt)
	}
}

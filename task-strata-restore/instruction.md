The Strata repository is checked out at `/workspace/strata`.

## Feature request: restore soft-deleted records

Strata supports soft delete (models with a `strata.Tombstone` field), but there is no supported way to undo it. Users currently write `db.WithArchived().Entity(&u).Update("deleted_at", nil)`, which also rewrites rows that were never deleted, runs the update/save hooks, ignores associations and silently "works" on models that have no soft-delete column.

Add a first-class `Restore` API.

### API

```go
func (db *Engine) Restore(value interface{}, conds ...interface{}) (tx *Engine)
var ErrNotSoftDeletable error // exported from package strata
```

Optional hooks a model can implement (same style as the existing BeforeDelete / AfterDelete hooks):

```go
BeforeRestore(tx *strata.Engine) error
AfterRestore(tx *strata.Engine) error
```

### Required behaviour

1. `db.Restore(&user)` restores the record(s) identified by the primary key(s) of `value`, which may be a pointer to a struct or to a slice of structs. Inline `conds` and chained `Filter(...)` work the same way they do for `Erase`.
2. Only rows that are currently soft deleted are changed. `RowsAffected` is the number of rows actually restored. Restoring a record that is not deleted is a no-op: no error, `RowsAffected == 0`, and nothing about the row changes.
3. After a successful restore, the soft-delete field of the passed-in value(s) is cleared in memory.
4. A model's auto-update timestamp (e.g. `UpdatedAt`) is refreshed on restored rows, using the session's `NowFunc`.
5. Like `Erase` / `Update`, `Restore` must refuse to touch the whole table: with no primary key and no conditions it returns `strata.ErrMissingWhereClause` and changes nothing, unless the session has `AllowGlobalUpdate`.
6. Calling `Restore` on a model without a `strata.Tombstone` field returns `strata.ErrNotSoftDeletable` and does not build or run any SQL.
7. `BeforeRestore` runs before the change and `AfterRestore` after it. The update/save hooks (`BeforeSave`, `BeforeUpdate`, `AfterUpdate`, `AfterSave`) must **not** run for a restore. An error from either restore hook is returned and the restore is rolled back. `Scope(&strata.Scope{SkipHooks: true})` skips the restore hooks.
8. `db.Select("Pets").Restore(&user)` also restores the user's soft-deleted has-one / has-many associations named in `Select`; `Select(clause.Associations)` restores all of them. Without `Select`, associations are left as they are.
9. In `DryRun` mode, `Restore` builds an `UPDATE` that sets the soft-delete column back to NULL and only matches rows whose soft-delete column `IS NOT NULL`.

Keep existing behaviour unchanged: all current tests must still pass. Do not modify existing test files.

### Ground rules

- Work in `/workspace/strata`. Use only the Go modules already present; do not add new dependencies or change `go.mod`.
- You may add your own tests while working, but existing test files, `tests/`, `utils/tests/` and `go.mod` are restored to their original state before grading, and any test files you added are removed. Grading uses hidden tests.
- When you are finished, simply stop. Your working tree is graded as you leave it.

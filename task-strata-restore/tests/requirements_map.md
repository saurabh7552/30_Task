| Req | What it checks | Hidden test |
|---|---|---|
| R1 | restore by primary key, RowsAffected=1, in-memory field cleared | TestRestoreSingleRecord |
| R2 | only deleted rows are touched | TestRestoreOnlyAffectsDeletedRows |
| R3 | slices, inline conds, chained Filter | TestRestoreTargeting |
| R4 | no conditions -> ErrMissingWhereClause; AllowGlobalUpdate works | TestRestoreRequiresConditions |
| R5 | non soft-deletable model -> ErrNotSoftDeletable, no SQL | TestRestoreNotSoftDeletable |
| R6 | UpdatedAt refreshed via NowFunc | TestRestoreTouchesUpdatedAt |
| R7 | restore hooks only; hook errors roll back; SkipHooks | TestRestoreHooks |
| R8 | Select / clause.Associations restores has-one/has-many | TestRestoreAssociations |
| R9 | DryRun SQL shape | TestRestoreSQL |
| R10 | live record: no-op, 0 rows, UpdatedAt untouched | TestRestoreLiveRecordIsNoOp |

Validation (run in this workspace, sqlite):
- untouched repo: 0/10, score 0.0
- reference solution (solution/fix.patch): 10/10, score 1.0, preserve set green
- naive one-liner (WithArchived().Entity().Update("deleted_at", nil)): 4/10, score 0.4

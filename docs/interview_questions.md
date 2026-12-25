# Oracle SQL & PL/SQL Interview Questions (Mapped to This Project)

## 1. Joins & Subqueries
**Q1: How do you find books that have never been borrowed?**
Use a `LEFT JOIN` from `BOOKS` to `BOOK_ISSUES` and filter `WHERE bi.issue_id IS NULL` (or `NOT EXISTS`).

**Q2: What is the difference between `WHERE` and `HAVING`?**
`WHERE` filters individual rows *before* grouping (`WHERE status = 'ISSUED'`), while `HAVING` filters grouped aggregates *after* `GROUP BY` (`HAVING SUM(fine_amount) > 0`).

---

## 2. Functions vs. Procedures
**Q3: Why is `calculate_fine` a function while `issue_book` is a procedure?**
`calculate_fine` computes and returns a single numeric value without performing DML, so it can be called inside SQL queries (`SELECT calculate_fine(issue_id) FROM book_issues`). `issue_book` performs DML (`INSERT`, `UPDATE`, `COMMIT`), which functions called from SQL cannot do.

---

## 3. PL/SQL Packages
**Q4: What are the benefits of organizing logic into `library_pkg`?**
1. Logical grouping of related subprograms.
2. Encapsulation via private helpers (`get_settings`, `validate_active_member`, `fulfill_next_reservation`).
3. Reduced dependency invalidation: changing the package body does not recompile callers unless the specification changes.

---

## 4. Triggers
**Q5: Why do the audit triggers in `08_audit_triggers.sql` NOT use `PRAGMA AUTONOMOUS_TRANSACTION`?**
If `issue_book` fails and executes `ROLLBACK`, the audit insert inside the same transaction rolls back too. An autonomous trigger would commit the audit entry even though the underlying issue failed.

---

## 5. Cursors (`%TYPE`, `%ROWTYPE`, `SQL%ROWCOUNT`)
**Q6: Compare explicit cursors, cursor FOR loops, and implicit cursors.**
- **Implicit cursor:** Automatically managed by Oracle for single-row `SELECT ... INTO` and DML (`SQL%ROWCOUNT` tells how many rows changed).
- **Explicit cursor (`OPEN` / `FETCH` / `CLOSE`):** Gives fine-grained control when processing multi-row results step by step (`show_member_borrowing_history`).
- **Cursor FOR loop:** Automatically opens, fetches into an implicit `%ROWTYPE` record, and closes on exit (`show_overdue_cursor_report`).

---

## 6. Concurrency & Locking (`SELECT ... FOR UPDATE`)
**Q7: How does `issue_book` prevent two librarians from issuing the last available copy at the exact same time?**
Session A executes `SELECT available_copies ... FROM books WHERE book_id = :id FOR UPDATE`, acquiring a row-level lock. Session B waits until Session A commits (`available_copies` becomes `0`) or rolls back. Once Session A commits, Session B reads `0` and raises `ORA-20023`.

---

## 7. Exception Handling & Transactions (`COMMIT` / `ROLLBACK`)
**Q8: Why does every DML procedure have `EXCEPTION WHEN OTHERS THEN ROLLBACK; RAISE;`?**
If an error occurs halfway through a multi-step operation (e.g., after inserting into `BOOK_ISSUES` but before updating `BOOKS`), `ROLLBACK` restores consistency before re-raising the error to the caller.

---

## 8. Analytical Functions (`ROW_NUMBER`, `RANK`, `DENSE_RANK`, `SUM() OVER`)
**Q9: How do `ROW_NUMBER()`, `RANK()`, and `DENSE_RANK()` differ when two books have the same borrow count?**
- `ROW_NUMBER()`: Always assigns distinct sequential numbers (`1, 2, 3`).
- `RANK()`: Ties get the same rank and leave gaps (`1, 1, 3`).
- `DENSE_RANK()`: Ties get the same rank without gaps (`1, 1, 2`).

---

## 9. Bulk Processing (`BULK COLLECT` & `FORALL`)
**Q10: Why are `BULK COLLECT` and `FORALL` faster than row-by-row cursor loops?**
Row-by-row PL/SQL loops cause a context switch between the PL/SQL engine and the SQL engine for every row. `BULK COLLECT` fetches rows into a collection in one trip, and `FORALL` sends batched DML statements back to SQL in one context switch (used in `expire_stale_reservations`).

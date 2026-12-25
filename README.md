# Library Management System — Oracle SQL & PL/SQL

An Oracle SQL and PL/SQL based Library Management System featuring book inventory management, borrowing and returns, fine calculation, reservations, database packages, triggers, cursors, and advanced reporting.

---

## Project Overview

Libraries handle interrelated workflows every day: tracking copy availability accurately, preventing members from exceeding borrowing limits, blocking inactive accounts, calculating overdue fines consistently, managing reservation queues for out-of-stock titles, and keeping an audit trail of changes.

This project solves those problems purely inside **Oracle Database** using relational constraints, atomic transactions, row-level locking, and modular PL/SQL subprograms—providing a clean, interview-ready portfolio project for **Junior Oracle PL/SQL Developer** roles.

---

## Technologies Used

- **Oracle Database** (compatible with Oracle FreeSQL, Oracle Database XE 18c/21c/23ai, and Oracle SQL Developer)
- **Oracle SQL** (DDL, DML, `JOIN`, `GROUP BY`, `HAVING`, subqueries, CTEs, analytical functions)
- **PL/SQL**
- **Stored Procedures & Functions**
- **PL/SQL Packages** (`library_pkg` specification, body, and private helpers)
- **Database Triggers** (`AFTER INSERT/UPDATE/DELETE` row-level audit triggers)
- **Cursors** (implicit cursors, explicit `OPEN`/`FETCH`/`CLOSE` cursors, cursor `FOR` loops, `SYS_REFCURSOR`)
- **Constraints & Indexes** (Primary/Foreign Keys, `UNIQUE`, `CHECK`, `IDENTITY` columns, function-based indexes)

---

## Key Features

- **Book Management:** Add, update, safely delete (only when unreferenced), search by title/author/category (`LIKE`), and summarize stock by category.
- **Member Registration & Lifecycle:** Register members with unique email/phone validation, update member details, view active loans and unpaid fines, and deactivate accounts.
- **Book Issue & Return:** Issue books with member validation, borrow-limit enforcement, and automatic `due_date` calculation; process returns with duplicate-return protection and stock restoration.
- **Book Availability Tracking:** Table-level `CHECK` constraints ensure `0 <= available_copies <= total_copies` at all times.
- **Fine Calculation:** `calculate_fine` computes overdue days using the configurable rate in `LIBRARY_SETTINGS` and records `UNPAID` fines in `FINES` upon late return.
- **Book Reservations:** Queue members for unavailable books, prevent duplicate active reservations via a function-based unique index, support cancellations, and auto-fulfill the earliest active reservation on return.
- **Audit Logging:** Triggers capture book changes, member status changes, and issue/return operations with `OLD` and `NEW` values in `AUDIT_LOG`.
- **Transaction History & Library Reports:** Borrowing history per member, most borrowed books, top borrowers, overdue loans, monthly issue/return stats, and fine summaries.
- **Advanced SQL & PL/SQL:** `BULK COLLECT`, `FORALL`, safe Dynamic SQL (`EXECUTE IMMEDIATE`), analytical ranking/running totals, CTEs (`WITH`), and optional `DBMS_SCHEDULER`.

---

## Database Architecture

The schema uses **7 normalized tables** (documented in detail in [docs/database_design.md](docs/database_design.md)):

| Table | Role | Key Constraints & Design Notes |
|---|---|---|
| `LIBRARY_SETTINGS` | Single-row library configuration (`setting_id = 1`) | Stores `fine_per_day`, `max_borrow_limit`, `loan_period_days`, `max_reservations`, `reservation_expiry_days` |
| `BOOKS` | Book catalog and copy inventory | `PK(book_id)`, `UNIQUE(isbn)`, `CHECK(available_copies >= 0 AND available_copies <= total_copies)` |
| `MEMBERS` | Member profiles and account status | `PK(member_id)`, `UNIQUE(email)`, `UNIQUE(phone)`, `CHECK(status IN ('ACTIVE','INACTIVE','SUSPENDED'))` |
| `BOOK_ISSUES` | Loan and return transactions | `FK(book_id)`, `FK(member_id)`, `due_date >= issue_date`; tracks returns directly via `return_date` and `status` (omitting a redundant `BOOK_RETURNS` table) |
| `FINES` | Overdue fines assessed on late returns | `UNIQUE(issue_id)`, `FK(issue_id)`, `FK(member_id)`, `overdue_days > 0`, `paid_date` paired strictly with `PAID` status |
| `RESERVATIONS` | Waiting queue for out-of-stock titles | `FK(book_id)`, `FK(member_id)`, function-based unique index `uq_active_reservation` allows one `ACTIVE` reservation per `(book_id, member_id)` |
| `AUDIT_LOG` | Audit history populated by triggers | Logs `table_name`, `record_id`, `action_type`, `old_value`, `new_value`, `changed_by`, `changed_at` |

### Entity-Relationship Diagram

```mermaid
erDiagram
    LIBRARY_SETTINGS {
        NUMBER setting_id PK
        NUMBER fine_per_day
        NUMBER max_borrow_limit
        NUMBER loan_period_days
        NUMBER max_reservations
        NUMBER reservation_expiry_days
        DATE updated_at
    }

    BOOKS {
        NUMBER book_id PK
        VARCHAR2 isbn UK
        VARCHAR2 title
        VARCHAR2 author
        VARCHAR2 category
        NUMBER total_copies
        NUMBER available_copies
    }

    MEMBERS {
        NUMBER member_id PK
        VARCHAR2 full_name
        VARCHAR2 email UK
        VARCHAR2 phone UK
        DATE membership_date
        VARCHAR2 status
    }

    BOOK_ISSUES {
        NUMBER issue_id PK
        NUMBER book_id FK
        NUMBER member_id FK
        DATE issue_date
        DATE due_date
        DATE return_date
        VARCHAR2 status
    }

    FINES {
        NUMBER fine_id PK
        NUMBER issue_id UK,FK
        NUMBER member_id FK
        NUMBER overdue_days
        NUMBER fine_amount
        VARCHAR2 paid_status
    }

    RESERVATIONS {
        NUMBER reservation_id PK
        NUMBER book_id FK
        NUMBER member_id FK
        DATE reservation_date
        VARCHAR2 status
        DATE processed_date
    }

    AUDIT_LOG {
        NUMBER audit_id PK
        VARCHAR2 table_name
        NUMBER record_id
        VARCHAR2 action_type
        VARCHAR2 old_value
        VARCHAR2 new_value
        VARCHAR2 changed_by
        TIMESTAMP changed_at
    }

    BOOKS ||--o{ BOOK_ISSUES : "borrowed in"
    MEMBERS ||--o{ BOOK_ISSUES : "borrows"
    BOOK_ISSUES ||--o| FINES : "incurs"
    MEMBERS ||--o{ FINES : "owes"
    BOOKS ||--o{ RESERVATIONS : "reserved in"
    MEMBERS ||--o{ RESERVATIONS : "places"
```

---

## Oracle Concepts Demonstrated

- **Joins & Subqueries:** `INNER JOIN`, `LEFT JOIN`, `CROSS JOIN`, correlated/scalar subqueries in [sql/10_library_reports.sql](sql/10_library_reports.sql).
- **Functions & Procedures:** `calculate_fine` (SQL-callable pure function) and modular DML procedures across [sql/02_book_management.sql](sql/02_book_management.sql)–[sql/09_reservation_management.sql](sql/09_reservation_management.sql).
- **Packages:** `library_pkg` specification and body with private helpers (`get_settings`, `validate_active_member`, `fulfill_next_reservation`) in [sql/07_library_package.sql](sql/07_library_package.sql).
- **Triggers:** Row-level `AFTER` triggers in [sql/08_audit_triggers.sql](sql/08_audit_triggers.sql) running inside the caller's transaction so rolled-back actions never leave phantom audit logs.
- **Explicit & Implicit Cursors:** `OPEN`/`FETCH`/`CLOSE`, `%ROWTYPE`, `%TYPE`, cursor `FOR` loops, and `SQL%ROWCOUNT` in [sql/11_cursor_reports.sql](sql/11_cursor_reports.sql).
- **Exception Handling:** Custom `RAISE_APPLICATION_ERROR` codes (`-20000` to `-20050`), `NO_DATA_FOUND`, and `DUP_VAL_ON_INDEX`.
- **`COMMIT` & `ROLLBACK`:** Atomic multi-table transactions with rollback on validation or runtime failure.
- **`SELECT ... FOR UPDATE`:** Row-level locking in `issue_book` and `return_book` to prevent race conditions on the last available copy or double returns.
- **`BULK COLLECT` & `FORALL`:** Batch expiration of stale reservations (`expire_stale_reservations`) in [sql/12_advanced_sql.sql](sql/12_advanced_sql.sql).
- **Analytical Functions:** `ROW_NUMBER()`, `RANK()`, `DENSE_RANK()`, and running totals via `SUM() OVER()` in [sql/10_library_reports.sql](sql/10_library_reports.sql) and [sql/12_advanced_sql.sql](sql/12_advanced_sql.sql).
- **Dynamic SQL:** Identifier-allowlisted `EXECUTE IMMEDIATE` search (`dynamic_book_search`) with bind variables in [sql/12_advanced_sql.sql](sql/12_advanced_sql.sql).

See [docs/interview_questions.md](docs/interview_questions.md) for interview Q&A mapped to each concept.

---

## Repository Structure

```text
LIBRARY_MANAGEMENT_SYSTEM_ORACLE_AND_PLSQL/
├── sql/
│   ├── 01_tables_and_sample_data.sql
│   ├── 02_book_management.sql
│   ├── 03_member_management.sql
│   ├── 04_issue_book_procedure.sql
│   ├── 05_return_book_procedure.sql
│   ├── 06_fine_calculation.sql
│   ├── 07_library_package.sql
│   ├── 08_audit_triggers.sql
│   ├── 09_reservation_management.sql
│   ├── 10_library_reports.sql
│   ├── 11_cursor_reports.sql
│   ├── 12_advanced_sql.sql
│   └── 13_test_cases.sql
├── docs/
│   ├── database_design.md
│   └── interview_questions.md
├── README.md
└── .gitignore
```

---

## Installation and Execution

> Always execute these files using **Run Script (`F5` in SQL Developer / Run Script in FreeSQL)** rather than **Run Statement (`Ctrl+Enter`)** so multi-statement SQL and PL/SQL blocks run sequentially with `SET SERVEROUTPUT ON;`.

### SQL Execution Order

Run `06_fine_calculation.sql` before `05_return_book_procedure.sql` because `return_book` calls `calculate_fine`:

1. `sql/01_tables_and_sample_data.sql`
2. `sql/02_book_management.sql`
3. `sql/03_member_management.sql`
4. `sql/06_fine_calculation.sql`
5. `sql/04_issue_book_procedure.sql`
6. `sql/05_return_book_procedure.sql`
7. `sql/09_reservation_management.sql`
8. `sql/07_library_package.sql`
9. `sql/08_audit_triggers.sql`
10. `sql/10_library_reports.sql`
11. `sql/11_cursor_reports.sql`
12. `sql/12_advanced_sql.sql`
13. `sql/13_test_cases.sql`

### Environment Instructions

- **Oracle FreeSQL:** Open a SQL Worksheet, paste each script in the execution order above, and click **Run Script**. *(Note: The optional `DBMS_SCHEDULER` block in `12_advanced_sql.sql` handles restricted `CREATE JOB` privileges gracefully.)*
- **Oracle SQL Developer:** Open each `.sql` file in the execution order above, choose your connection, and press **`F5` (Run Script)**.
- **Oracle Database XE (`SQL*Plus` / `SQLcl`):** Connect to your pluggable database using your local database user (never store credentials in scripts), enable output with `SET SERVEROUTPUT ON;`, and execute each script with `@sql/<filename>.sql` in the order above.

---

## Testing

[sql/13_test_cases.sql](sql/13_test_cases.sql) provides an automated PL/SQL test suite covering **18 test scenarios** plus a two-session manual concurrency demo:

1. Successful book registration (`library_pkg.add_book`)
2. Duplicate book registration rejection (`-20003`)
3. Successful member registration (`library_pkg.register_member`)
4. Duplicate member registration rejection (`-20011`)
5. Successful book issue (`library_pkg.issue_book`)
6. Issuing an unavailable book rejection (`-20023`)
7. Issuing a book to an `INACTIVE` member rejection (`-20021`)
8. Borrowing limit exceeded rejection (`-20022`)
9. Successful on-time book return (`library_pkg.return_book`, fine = `0`)
10. Duplicate return rejection (`-20031`)
11. Unknown issue ID return rejection (`-20030`)
12. Overdue fine calculation (`library_pkg.calculate_fine`)
13. On-time fine calculation (`0`)
14. Successful book reservation (`library_pkg.reserve_book`)
15. Duplicate active reservation rejection (`-20041`)
16. Reservation cancellation (`library_pkg.cancel_reservation`)
17. Explicit `ROLLBACK` data consistency check
18. Last-available-copy concurrency protection (`SELECT ... FOR UPDATE`)

**Execution Status:** These scripts were statically reviewed for Oracle SQL/PL/SQL syntax and dependency ordering, and have **not yet been executed against a live Oracle Database instance** in this environment. Run `sql/13_test_cases.sql` in your Oracle FreeSQL or XE environment to capture live pass/fail output.

---

## Future Improvements

- Add a `FINE_PAYMENTS` or partial-payment workflow for splitting large overdue fines.
- Add automated unit test assertions using **utPLSQL**.
- Build an **Oracle APEX** web interface on top of `library_pkg` while keeping all business logic in PL/SQL.
- Add book copy barcodes (`BOOK_COPIES` child table) for tracking physical condition per copy.

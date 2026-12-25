# Database Design Document — Library Management System

## 1. Entity-Relationship Overview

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
        VARCHAR2 publisher
        NUMBER published_year
        NUMBER total_copies
        NUMBER available_copies
        DATE created_at
        DATE updated_at
    }

    MEMBERS {
        NUMBER member_id PK
        VARCHAR2 full_name
        VARCHAR2 email UK
        VARCHAR2 phone UK
        VARCHAR2 address
        DATE membership_date
        VARCHAR2 status
        DATE created_at
        DATE updated_at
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
        DATE fine_date
        DATE paid_date
    }

    RESERVATIONS {
        NUMBER reservation_id PK
        NUMBER book_id FK
        NUMBER member_id FK
        DATE reservation_date
        VARCHAR2 status
        DATE processed_date
        VARCHAR2 remarks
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

    BOOKS ||--o{ BOOK_ISSUES : "is borrowed in"
    MEMBERS ||--o{ BOOK_ISSUES : "borrows"
    BOOK_ISSUES ||--o| FINES : "incurs"
    MEMBERS ||--o{ FINES : "owes"
    BOOKS ||--o{ RESERVATIONS : "is reserved in"
    MEMBERS ||--o{ RESERVATIONS : "places"
```

---

## 2. Table Details & Business Rules

| Table | Purpose | Key Constraints |
|---|---|---|
| `LIBRARY_SETTINGS` | Single-row rules table (`setting_id = 1`) | `chk_settings_single`, positive limits (`max_borrow_limit > 0`, `loan_period_days > 0`), `fine_per_day >= 0` |
| `BOOKS` | Book catalog & copy inventory | `UNIQUE(isbn)`, `available_copies >= 0`, `available_copies <= total_copies` |
| `MEMBERS` | Member profiles & status | `UNIQUE(email)`, `UNIQUE(phone)`, `status IN ('ACTIVE', 'INACTIVE', 'SUSPENDED')` |
| `BOOK_ISSUES` | Loan & return lifecycle | `FK(book_id)`, `FK(member_id)`, `due_date >= issue_date`, `return_date IS NULL OR return_date >= issue_date` |
| `FINES` | Overdue fine records | `UNIQUE(issue_id)` (1 fine per issue), `overdue_days > 0`, `paid_date` paired strictly with `paid_status = 'PAID'` |
| `RESERVATIONS` | Queue for out-of-stock books | Function-based unique index `uq_active_reservation` allows only 1 `'ACTIVE'` reservation per `(book_id, member_id)` |
| `AUDIT_LOG` | Trigger-captured history | Records `table_name`, `record_id`, `action_type`, `old_value`, `new_value`, `changed_by`, `changed_at` |

---

## 3. Key Architecture Decisions

1. **Why `BOOK_RETURNS` is intentionally omitted:**
   Each book return closes one `BOOK_ISSUES` row in a 1-to-1 relationship by populating `return_date` and setting `status = 'RETURNED'`. A separate `BOOK_RETURNS` table would duplicate keys and add unnecessary joins.
2. **Function-Based Unique Index for Active Reservations:**
   `CREATE UNIQUE INDEX uq_active_reservation ON reservations (CASE WHEN status = 'ACTIVE' THEN book_id END, CASE WHEN status = 'ACTIVE' THEN member_id END);`
   Oracle B-tree indexes omit rows where every indexed expression is `NULL`. This enforces uniqueness for `'ACTIVE'` reservations while preserving `'CANCELLED'` and `'FULFILLED'` history.
3. **Concurrency Control with `SELECT ... FOR UPDATE`:**
   - `issue_book` locks the `MEMBERS` row (to serialize concurrent borrow-limit checks) and the `BOOKS` row (to prevent two sessions from reading `available_copies = 1` and issuing the last copy twice).
   - `return_book` locks the `BOOK_ISSUES` row and `BOOKS` row to prevent double-returns.
4. **Transaction Atomicity in Audit Triggers:**
   `AUDIT_LOG` triggers run in the caller's transaction (not `PRAGMA AUTONOMOUS_TRANSACTION`), so if a procedure rolls back after an error, phantom audit rows are rolled back automatically.

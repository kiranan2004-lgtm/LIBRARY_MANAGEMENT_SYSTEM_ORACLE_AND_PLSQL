-- =============================================================================
-- File:        12_advanced_sql.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      10 - Advanced Oracle SQL & PL/SQL
-- Description: Practical examples of BULK COLLECT, FORALL, Dynamic SQL
--              (EXECUTE IMMEDIATE), ROW_NUMBER(), RANK(), DENSE_RANK(),
--              SUM() OVER(), CTEs (WITH clause), and DBMS_SCHEDULER.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

-- -----------------------------------------------------------------------------
-- 1. BULK COLLECT & FORALL
--    Fetches all expired ACTIVE reservations in bulk and updates them in a
--    single context switch using FORALL (faster than row-by-row LOOP updates).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE expire_stale_reservations (
    p_expiry_days IN NUMBER DEFAULT NULL
) IS
    TYPE t_res_id_tab IS TABLE OF reservations.reservation_id%TYPE;
    v_res_ids     t_res_id_tab;
    v_days_limit  library_settings.reservation_expiry_days%TYPE;
BEGIN
    IF p_expiry_days IS NULL THEN
        SELECT reservation_expiry_days
        INTO v_days_limit
        FROM library_settings
        WHERE setting_id = 1;
    ELSE
        v_days_limit := p_expiry_days;
    END IF;

    -- BULK COLLECT loads all matching IDs in one SQL-to-PL/SQL fetch
    SELECT reservation_id
    BULK COLLECT INTO v_res_ids
    FROM reservations
    WHERE status = 'ACTIVE'
      AND reservation_date < TRUNC(SYSDATE) - v_days_limit;

    IF v_res_ids.COUNT = 0 THEN
        DBMS_OUTPUT.PUT_LINE('No stale reservations older than ' || v_days_limit || ' day(s) found.');
        RETURN;
    END IF;

    -- FORALL sends all updates in one bulk bind to the SQL engine
    FORALL i IN 1 .. v_res_ids.COUNT
        UPDATE reservations
        SET status         = 'EXPIRED',
            processed_date = TRUNC(SYSDATE),
            remarks        = 'Expired automatically after ' || v_days_limit || ' days'
        WHERE reservation_id = v_res_ids(i);

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Expired ' || SQL%ROWCOUNT || ' stale reservation(s) via BULK COLLECT + FORALL.');
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END expire_stale_reservations;
/

-- -----------------------------------------------------------------------------
-- 2. Dynamic SQL using EXECUTE IMMEDIATE (Safe Column Allowlist + Bind Variable)
--    Allows searching BOOKS by a runtime-chosen column without SQL injection.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE dynamic_book_search (
    p_search_by    IN VARCHAR2, -- 'TITLE', 'AUTHOR', or 'CATEGORY'
    p_search_value IN VARCHAR2
) IS
    v_col_name VARCHAR2(30);
    v_sql      VARCHAR2(1000);
    v_rc       SYS_REFCURSOR;
    v_book_id  books.book_id%TYPE;
    v_title    books.title%TYPE;
    v_author   books.author%TYPE;
    v_category books.category%TYPE;
    v_avail    books.available_copies%TYPE;
BEGIN
    -- Strict allowlist prevents SQL injection on identifiers
    CASE UPPER(TRIM(p_search_by))
        WHEN 'TITLE'    THEN v_col_name := 'TITLE';
        WHEN 'AUTHOR'   THEN v_col_name := 'AUTHOR';
        WHEN 'CATEGORY' THEN v_col_name := 'CATEGORY';
        ELSE
            RAISE_APPLICATION_ERROR(-20050, 'Invalid search column. Use TITLE, AUTHOR, or CATEGORY.');
    END CASE;

    v_sql := 'SELECT book_id, title, author, category, available_copies ' ||
             'FROM books ' ||
             'WHERE UPPER(' || v_col_name || ') LIKE ''%'' || UPPER(:1) || ''%'' ' ||
             'ORDER BY title';

    OPEN v_rc FOR v_sql USING TRIM(p_search_value);
    DBMS_OUTPUT.PUT_LINE('--- Dynamic Search (' || v_col_name || ' contains "' || p_search_value || '") ---');
    LOOP
        FETCH v_rc INTO v_book_id, v_title, v_author, v_category, v_avail;
        EXIT WHEN v_rc%NOTFOUND;
        DBMS_OUTPUT.PUT_LINE(
            'ID: ' || v_book_id || ' | ' || v_title || ' | ' || v_author ||
            ' | ' || v_category || ' | Available: ' || v_avail
        );
    END LOOP;
    CLOSE v_rc;
END dynamic_book_search;
/

-- Demonstrate EXECUTE IMMEDIATE for DDL/DML summary count
DECLARE
    v_table_name VARCHAR2(30) := 'BOOKS';
    v_row_count  NUMBER;
BEGIN
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM ' || DBMS_ASSERT.SIMPLE_SQL_NAME(v_table_name)
        INTO v_row_count;
    DBMS_OUTPUT.PUT_LINE('EXECUTE IMMEDIATE count on ' || v_table_name || ': ' || v_row_count);
END;
/

BEGIN
    dynamic_book_search('CATEGORY', 'Database');
END;
/

-- -----------------------------------------------------------------------------
-- 3. Analytical Functions: ROW_NUMBER(), RANK(), DENSE_RANK(), SUM() OVER()
-- -----------------------------------------------------------------------------

-- 3.1 Comparing ROW_NUMBER, RANK, and DENSE_RANK on book borrow popularity
SELECT
    b.category,
    b.title,
    COUNT(bi.issue_id) AS borrow_count,
    ROW_NUMBER() OVER (PARTITION BY b.category ORDER BY COUNT(bi.issue_id) DESC, b.title) AS row_num_in_cat,
    RANK()       OVER (PARTITION BY b.category ORDER BY COUNT(bi.issue_id) DESC)          AS rank_in_cat,
    DENSE_RANK() OVER (PARTITION BY b.category ORDER BY COUNT(bi.issue_id) DESC)          AS dense_rank_in_cat
FROM books b
LEFT JOIN book_issues bi ON bi.book_id = b.book_id
GROUP BY b.category, b.title
ORDER BY b.category, borrow_count DESC, b.title;

-- 3.2 Running Total of Assessed Fines Using SUM() OVER()
SELECT
    fine_id,
    fine_date,
    member_id,
    fine_amount,
    paid_status,
    SUM(fine_amount) OVER (ORDER BY fine_date, fine_id) AS running_total_fines
FROM fines
ORDER BY fine_date, fine_id;

-- -----------------------------------------------------------------------------
-- 4. Common Table Expressions (WITH Clause)
--    Combines borrowing stats, overdue counts, and fine balances per member.
-- -----------------------------------------------------------------------------
WITH member_loans AS (
    SELECT
        member_id,
        COUNT(*) AS total_loans,
        COUNT(CASE WHEN status = 'ISSUED' THEN 1 END) AS active_loans,
        COUNT(CASE WHEN status = 'ISSUED' AND TRUNC(due_date) < TRUNC(SYSDATE) THEN 1 END) AS overdue_loans
    FROM book_issues
    GROUP BY member_id
),
member_fines AS (
    SELECT
        member_id,
        NVL(SUM(CASE WHEN paid_status = 'UNPAID' THEN fine_amount ELSE 0 END), 0) AS unpaid_fines,
        NVL(SUM(CASE WHEN paid_status = 'PAID'   THEN fine_amount ELSE 0 END), 0) AS paid_fines
    FROM fines
    GROUP BY member_id
)
SELECT
    m.member_id,
    m.full_name,
    m.status,
    NVL(ml.total_loans, 0)   AS total_loans,
    NVL(ml.active_loans, 0)  AS active_loans,
    NVL(ml.overdue_loans, 0) AS overdue_loans,
    NVL(mf.unpaid_fines, 0)  AS unpaid_fines,
    NVL(mf.paid_fines, 0)    AS paid_fines
FROM members m
LEFT JOIN member_loans ml ON ml.member_id = m.member_id
LEFT JOIN member_fines mf ON mf.member_id = m.member_id
ORDER BY overdue_loans DESC, unpaid_fines DESC, m.member_id;

-- -----------------------------------------------------------------------------
-- 5. DBMS_SCHEDULER (Optional — Requires CREATE JOB Privilege)
--    Schedules daily automatic expiration of stale reservations at 01:00 AM.
--    Note: On restricted environments like FreeSQL without CREATE JOB,
--          this block catches ORA-01031 / insufficient privileges gracefully.
-- -----------------------------------------------------------------------------
BEGIN
    BEGIN
        DBMS_SCHEDULER.DROP_JOB(job_name => 'JOB_EXPIRE_RESERVATIONS', force => TRUE);
    EXCEPTION
        WHEN OTHERS THEN NULL;
    END;

    DBMS_SCHEDULER.CREATE_JOB (
        job_name        => 'JOB_EXPIRE_RESERVATIONS',
        job_type        => 'STORED_PROCEDURE',
        job_action      => 'EXPIRE_STALE_RESERVATIONS',
        start_date      => SYSTIMESTAMP,
        repeat_interval => 'FREQ=DAILY;BYHOUR=1;BYMINUTE=0;BYSECOND=0',
        enabled         => TRUE,
        comments        => 'Daily cleanup of expired library book reservations'
    );
    DBMS_OUTPUT.PUT_LINE('DBMS_SCHEDULER job JOB_EXPIRE_RESERVATIONS created successfully.');
EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE(
            'DBMS_SCHEDULER skipped (optional in restricted schemas like FreeSQL): ' || SQLERRM
        );
END;
/

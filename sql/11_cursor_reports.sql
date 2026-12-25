-- =============================================================================
-- File:        11_cursor_reports.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      9 - Cursor-Based Reports
-- Description: Demonstrates explicit cursors (OPEN/FETCH/CLOSE), cursor FOR
--              loops, implicit cursors (SQL%ROWCOUNT), %ROWTYPE, %TYPE, and
--              a member borrowing history report procedure.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

-- -----------------------------------------------------------------------------
-- 1. Explicit Cursor with OPEN / FETCH / CLOSE, %TYPE, and %ROWTYPE
--    Procedure: show_member_borrowing_history
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE show_member_borrowing_history (
    p_member_id IN members.member_id%TYPE
) IS
    v_member_rec members%ROWTYPE;

    CURSOR c_history (cp_member_id members.member_id%TYPE) IS
        SELECT
            bi.issue_id,
            b.title,
            b.author,
            bi.issue_date,
            bi.due_date,
            bi.return_date,
            bi.status,
            NVL(f.fine_amount, 0) AS fine_amount,
            NVL(f.paid_status, 'NONE') AS fine_status
        FROM book_issues bi
        JOIN books b ON b.book_id = bi.book_id
        LEFT JOIN fines f ON f.issue_id = bi.issue_id
        WHERE bi.member_id = cp_member_id
        ORDER BY bi.issue_date DESC, bi.issue_id DESC;

    v_hist_rec c_history%ROWTYPE;
    v_count    NUMBER := 0;
BEGIN
    -- Implicit cursor (SELECT ... INTO)
    SELECT *
    INTO v_member_rec
    FROM members
    WHERE member_id = p_member_id;

    DBMS_OUTPUT.PUT_LINE('================================================================');
    DBMS_OUTPUT.PUT_LINE('BORROWING HISTORY FOR: ' || v_member_rec.full_name ||
                         ' (ID: ' || v_member_rec.member_id || ', Status: ' || v_member_rec.status || ')');
    DBMS_OUTPUT.PUT_LINE('================================================================');

    -- Explicit cursor lifecycle: OPEN -> FETCH loop -> CLOSE
    OPEN c_history(p_member_id);
    LOOP
        FETCH c_history INTO v_hist_rec;
        EXIT WHEN c_history%NOTFOUND;

        v_count := v_count + 1;
        DBMS_OUTPUT.PUT_LINE(
            'Issue #' || v_hist_rec.issue_id ||
            ' | ' || RPAD(SUBSTR(v_hist_rec.title, 1, 28), 28) ||
            ' | Issued: ' || TO_CHAR(v_hist_rec.issue_date, 'YYYY-MM-DD') ||
            ' | Due: ' || TO_CHAR(v_hist_rec.due_date, 'YYYY-MM-DD') ||
            ' | Returned: ' || NVL(TO_CHAR(v_hist_rec.return_date, 'YYYY-MM-DD'), 'NOT RETURNED') ||
            ' | Status: ' || v_hist_rec.status ||
            ' | Fine: ' || v_hist_rec.fine_amount || ' (' || v_hist_rec.fine_status || ')'
        );
    END LOOP;
    CLOSE c_history;

    IF v_count = 0 THEN
        DBMS_OUTPUT.PUT_LINE('No borrowing records found for this member.');
    ELSE
        DBMS_OUTPUT.PUT_LINE('Total records displayed: ' || v_count);
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        DBMS_OUTPUT.PUT_LINE('Error: Member ID ' || p_member_id || ' does not exist.');
END show_member_borrowing_history;
/

-- -----------------------------------------------------------------------------
-- 2. Cursor FOR Loop Example: Overdue Loans Summary
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE show_overdue_cursor_report IS
    CURSOR c_overdue IS
        SELECT
            bi.issue_id,
            m.full_name,
            b.title,
            bi.due_date,
            TRUNC(SYSDATE) - TRUNC(bi.due_date) AS days_overdue
        FROM book_issues bi
        JOIN members m ON m.member_id = bi.member_id
        JOIN books   b ON b.book_id   = bi.book_id
        WHERE bi.status = 'ISSUED'
          AND TRUNC(bi.due_date) < TRUNC(SYSDATE)
        ORDER BY days_overdue DESC;

    v_total NUMBER := 0;
BEGIN
    DBMS_OUTPUT.PUT_LINE('--- Overdue Books Report (Cursor FOR Loop) ---');
    FOR r IN c_overdue LOOP
        v_total := v_total + 1;
        DBMS_OUTPUT.PUT_LINE(
            'Issue #' || r.issue_id ||
            ' | Member: ' || r.full_name ||
            ' | Book: ' || r.title ||
            ' | Due: ' || TO_CHAR(r.due_date, 'YYYY-MM-DD') ||
            ' | Overdue: ' || r.days_overdue || ' day(s)'
        );
    END LOOP;

    IF v_total = 0 THEN
        DBMS_OUTPUT.PUT_LINE('No overdue books right now.');
    END IF;
END show_overdue_cursor_report;
/

-- -----------------------------------------------------------------------------
-- 3. Implicit Cursor & SQL%ROWCOUNT Example
--    Demonstrates checking how many rows a DML statement affected.
-- -----------------------------------------------------------------------------
DECLARE
    v_updated_rows NUMBER;
BEGIN
    -- Touch updated_at on ACTIVE reservations to demonstrate SQL%ROWCOUNT
    UPDATE reservations
    SET remarks = NVL(remarks, 'Active queue')
    WHERE status = 'ACTIVE';

    v_updated_rows := SQL%ROWCOUNT;
    DBMS_OUTPUT.PUT_LINE('Implicit cursor SQL%ROWCOUNT: ' || v_updated_rows || ' active reservation(s) checked.');
    ROLLBACK; -- Do not alter sample data permanently in this demo block
END;
/

-- Sample calls (anonymous PL/SQL block works across FreeSQL, XE, and SQL Developer)
BEGIN
    show_member_borrowing_history(3);
    show_overdue_cursor_report;
END;
/

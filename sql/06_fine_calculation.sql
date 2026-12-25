-- =============================================================================
-- File:        06_fine_calculation.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      5 - Fine Calculation
-- Description: Creates the calculate_fine function (configurable rate from
--              LIBRARY_SETTINGS), a pay_fine procedure, and fine reporting queries.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- Note:        Run this file BEFORE 05_return_book_procedure.sql because
--              return_book calls calculate_fine.
-- =============================================================================

SET SERVEROUTPUT ON;

-- -----------------------------------------------------------------------------
-- 1. Function: calculate_fine
--    Calculates overdue fine for an issue record.
--    - If the book is already returned, compares return_date vs due_date.
--    - If still issued, compares p_as_of_date (defaults to TRUNC(SYSDATE)) vs due_date.
--    - Returns 0 when returned on or before due_date.
--    - Raises ORA-20030 if issue_id does not exist.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION calculate_fine (
    p_issue_id   IN book_issues.issue_id%TYPE,
    p_as_of_date IN DATE DEFAULT NULL
) RETURN NUMBER IS
    v_due_date       book_issues.due_date%TYPE;
    v_return_date    book_issues.return_date%TYPE;
    v_fine_per_day   library_settings.fine_per_day%TYPE;
    v_effective_date DATE;
    v_overdue_days   NUMBER;
BEGIN
    SELECT due_date, return_date
    INTO v_due_date, v_return_date
    FROM book_issues
    WHERE issue_id = p_issue_id;

    SELECT fine_per_day
    INTO v_fine_per_day
    FROM library_settings
    WHERE setting_id = 1;

    v_effective_date := TRUNC(NVL(v_return_date, NVL(p_as_of_date, SYSDATE)));
    v_overdue_days   := GREATEST(0, v_effective_date - TRUNC(v_due_date));

    RETURN ROUND(v_overdue_days * v_fine_per_day, 2);
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20030, 'Invalid issue_id: ' || p_issue_id || ' does not exist.');
END calculate_fine;
/

-- -----------------------------------------------------------------------------
-- 2. Procedure: pay_fine (Marks an unpaid fine as PAID)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE pay_fine (
    p_fine_id IN fines.fine_id%TYPE
) IS
    v_paid_status fines.paid_status%TYPE;
    v_amount      fines.fine_amount%TYPE;
BEGIN
    SELECT paid_status, fine_amount
    INTO v_paid_status, v_amount
    FROM fines
    WHERE fine_id = p_fine_id
    FOR UPDATE;

    IF v_paid_status = 'PAID' THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20035, 'Fine ID ' || p_fine_id || ' is already marked as PAID.');
    ELSIF v_paid_status = 'WAIVED' THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20036, 'Fine ID ' || p_fine_id || ' was WAIVED and cannot be paid.');
    END IF;

    UPDATE fines
    SET paid_status = 'PAID',
        paid_date   = TRUNC(SYSDATE)
    WHERE fine_id = p_fine_id;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Fine ID ' || p_fine_id || ' (Amount: ' || v_amount || ') paid successfully.');
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20037, 'Fine ID ' || p_fine_id || ' not found.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END pay_fine;
/

-- -----------------------------------------------------------------------------
-- 3. Fine Reporting Queries (Using calculate_fine Directly in SQL)
-- -----------------------------------------------------------------------------

-- 3.1 Live fine preview for all active and returned loans
SELECT
    bi.issue_id,
    m.full_name,
    b.title,
    bi.due_date,
    bi.return_date,
    bi.status,
    GREATEST(0, TRUNC(NVL(bi.return_date, SYSDATE)) - TRUNC(bi.due_date)) AS overdue_days,
    calculate_fine(bi.issue_id) AS calculated_fine
FROM book_issues bi
JOIN members m ON m.member_id = bi.member_id
JOIN books   b ON b.book_id   = bi.book_id
ORDER BY calculated_fine DESC, bi.issue_id;

-- 3.2 Fine summary by payment status
SELECT
    paid_status,
    COUNT(*)         AS fine_count,
    SUM(fine_amount) AS total_amount
FROM fines
GROUP BY paid_status
ORDER BY paid_status;

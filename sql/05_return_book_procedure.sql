-- =============================================================================
-- File:        05_return_book_procedure.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      4 - Book Return Management
-- Description: Creates the return_book procedure to validate issue records,
--              prevent duplicate returns, update return date, restore available
--              copies, calculate/record overdue fines, and process waiting
--              reservations within a single atomic transaction.
-- Prerequisites: Run 01_tables_and_sample_data.sql AND 06_fine_calculation.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

CREATE OR REPLACE PROCEDURE return_book (
    p_issue_id    IN  book_issues.issue_id%TYPE,
    p_return_date IN  DATE DEFAULT TRUNC(SYSDATE),
    p_fine_amount OUT fines.fine_amount%TYPE
) IS
    v_book_id        book_issues.book_id%TYPE;
    v_member_id      book_issues.member_id%TYPE;
    v_issue_date     book_issues.issue_date%TYPE;
    v_due_date       book_issues.due_date%TYPE;
    v_status         book_issues.status%TYPE;
    v_book_title     books.title%TYPE;
    v_overdue_days   NUMBER;
    v_eff_return     DATE := TRUNC(NVL(p_return_date, SYSDATE));
    v_next_res_id    reservations.reservation_id%TYPE;
    v_next_member_id reservations.member_id%TYPE;
BEGIN
    -- 1. Validate issue record and lock it to prevent concurrent double-return
    BEGIN
        SELECT book_id, member_id, issue_date, due_date, status
        INTO v_book_id, v_member_id, v_issue_date, v_due_date, v_status
        FROM book_issues
        WHERE issue_id = p_issue_id
        FOR UPDATE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20030, 'Invalid return: Issue ID ' || p_issue_id || ' does not exist.');
    END;

    -- 2. Prevent returning an already-returned book
    IF v_status = 'RETURNED' THEN
        RAISE_APPLICATION_ERROR(
            -20031,
            'Issue ID ' || p_issue_id || ' has already been returned.'
        );
    END IF;

    -- 3. Ensure return date is not earlier than issue date
    IF v_eff_return < TRUNC(v_issue_date) THEN
        RAISE_APPLICATION_ERROR(
            -20032,
            'Return date (' || TO_CHAR(v_eff_return, 'YYYY-MM-DD') ||
            ') cannot be earlier than issue date (' || TO_CHAR(v_issue_date, 'YYYY-MM-DD') || ').'
        );
    END IF;

    -- 4. Lock parent book row and restore available_copies
    SELECT title
    INTO v_book_title
    FROM books
    WHERE book_id = v_book_id
    FOR UPDATE;

    UPDATE book_issues
    SET return_date = v_eff_return,
        status      = 'RETURNED'
    WHERE issue_id = p_issue_id;

    UPDATE books
    SET available_copies = available_copies + 1,
        updated_at       = SYSDATE
    WHERE book_id = v_book_id;

    -- 5. Calculate overdue days and applicable fine using calculate_fine
    v_overdue_days := GREATEST(0, v_eff_return - TRUNC(v_due_date));
    p_fine_amount  := calculate_fine(p_issue_id, v_eff_return);

    IF v_overdue_days > 0 AND p_fine_amount > 0 THEN
        INSERT INTO fines (
            issue_id, member_id, overdue_days, fine_amount, paid_status, fine_date, paid_date
        ) VALUES (
            p_issue_id, v_member_id, v_overdue_days, p_fine_amount, 'UNPAID', v_eff_return, NULL
        );
    END IF;

    -- 6. Process the oldest ACTIVE reservation for this book (if any)
    BEGIN
        SELECT reservation_id, member_id
        INTO v_next_res_id, v_next_member_id
        FROM reservations
        WHERE book_id = v_book_id
          AND status = 'ACTIVE'
        ORDER BY reservation_date ASC, reservation_id ASC
        FETCH FIRST 1 ROW ONLY;

        UPDATE reservations
        SET status         = 'FULFILLED',
            processed_date = v_eff_return,
            remarks        = 'Book available upon return of issue ID ' || p_issue_id
        WHERE reservation_id = v_next_res_id;

        DBMS_OUTPUT.PUT_LINE(
            'Reservation notice: Reservation ID ' || v_next_res_id ||
            ' for Member ID ' || v_next_member_id || ' marked FULFILLED.'
        );
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            NULL; -- No waiting reservations for this book
    END;

    COMMIT;

    DBMS_OUTPUT.PUT_LINE(
        'Book returned successfully. Issue ID: ' || p_issue_id ||
        ' | Book: ' || v_book_title ||
        ' | Overdue Days: ' || v_overdue_days ||
        ' | Fine: ' || TO_CHAR(p_fine_amount, '999,990.00')
    );
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END return_book;
/

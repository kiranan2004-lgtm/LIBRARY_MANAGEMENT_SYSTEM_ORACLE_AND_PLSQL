-- =============================================================================
-- File:        04_issue_book_procedure.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      3 - Book Issue Management
-- Description: Creates the issue_book procedure with member validation,
--              borrowing-limit enforcement, row-level locking (SELECT FOR UPDATE)
--              to prevent concurrent last-copy issues, and exception handling.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

CREATE OR REPLACE PROCEDURE issue_book (
    p_member_id IN  members.member_id%TYPE,
    p_book_id   IN  books.book_id%TYPE,
    p_issue_id  OUT book_issues.issue_id%TYPE
) IS
    v_member_status    members.status%TYPE;
    v_member_name      members.full_name%TYPE;
    v_book_title       books.title%TYPE;
    v_avail_copies     books.available_copies%TYPE;
    v_max_borrow_limit library_settings.max_borrow_limit%TYPE;
    v_loan_period_days library_settings.loan_period_days%TYPE;
    v_active_issues    NUMBER;
    v_due_date         DATE;
BEGIN
    -- 1. Load configurable library rules
    SELECT max_borrow_limit, loan_period_days
    INTO v_max_borrow_limit, v_loan_period_days
    FROM library_settings
    WHERE setting_id = 1;

    -- 2. Validate member existence & lock member row to serialize borrow-limit checks
    BEGIN
        SELECT status, full_name
        INTO v_member_status, v_member_name
        FROM members
        WHERE member_id = p_member_id
        FOR UPDATE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20012, 'Member ID ' || p_member_id || ' does not exist.');
    END;

    -- 3. Block inactive or suspended members
    IF v_member_status <> 'ACTIVE' THEN
        RAISE_APPLICATION_ERROR(
            -20021,
            'Member "' || v_member_name || '" (ID ' || p_member_id || ') is ' ||
            v_member_status || ' and cannot borrow books.'
        );
    END IF;

    -- 4. Enforce maximum borrowing limit
    SELECT COUNT(*)
    INTO v_active_issues
    FROM book_issues
    WHERE member_id = p_member_id
      AND status = 'ISSUED';

    IF v_active_issues >= v_max_borrow_limit THEN
        RAISE_APPLICATION_ERROR(
            -20022,
            'Borrowing limit reached for "' || v_member_name || '": ' ||
            v_active_issues || ' of ' || v_max_borrow_limit || ' allowed books currently issued.'
        );
    END IF;

    -- 5. Validate book existence & lock row to prevent concurrent issue of last copy
    BEGIN
        SELECT title, available_copies
        INTO v_book_title, v_avail_copies
        FROM books
        WHERE book_id = p_book_id
        FOR UPDATE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20005, 'Book ID ' || p_book_id || ' does not exist.');
    END;

    -- 6. Prevent issuing unavailable books
    IF v_avail_copies <= 0 THEN
        RAISE_APPLICATION_ERROR(
            -20023,
            'Book "' || v_book_title || '" (ID ' || p_book_id || ') has 0 available copies.'
        );
    END IF;

    -- 7. Record the issue and decrement available copies
    v_due_date := TRUNC(SYSDATE) + v_loan_period_days;

    INSERT INTO book_issues (
        book_id, member_id, issue_date, due_date, return_date, status
    ) VALUES (
        p_book_id, p_member_id, TRUNC(SYSDATE), v_due_date, NULL, 'ISSUED'
    )
    RETURNING issue_id INTO p_issue_id;

    UPDATE books
    SET available_copies = available_copies - 1,
        updated_at       = SYSDATE
    WHERE book_id = p_book_id;

    -- 8. If this member had an ACTIVE reservation for this book, mark it FULFILLED
    UPDATE reservations
    SET status         = 'FULFILLED',
        processed_date = TRUNC(SYSDATE),
        remarks        = 'Fulfilled upon issue ID ' || p_issue_id
    WHERE book_id = p_book_id
      AND member_id = p_member_id
      AND status = 'ACTIVE';

    COMMIT;

    DBMS_OUTPUT.PUT_LINE(
        'Book issued successfully. Issue ID: ' || p_issue_id ||
        ' | Member: ' || v_member_name ||
        ' | Book: ' || v_book_title ||
        ' | Due Date: ' || TO_CHAR(v_due_date, 'YYYY-MM-DD')
    );
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END issue_book;
/

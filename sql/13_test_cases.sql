-- =============================================================================
-- File:        13_test_cases.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Section:     7 - Automated Test Suite (All 18 Required Scenarios)
-- Description: Executes automated tests for book management, member
--              registration, issuing, returning, fines, reservations, rollback,
--              and last-copy concurrency protection via library_pkg.
-- Prerequisites: Run 01 through 09 (or at minimum 01, 07, 08) before running this.
-- =============================================================================

SET SERVEROUTPUT ON;

DECLARE
    v_test_book_id   books.book_id%TYPE;
    v_test_member_id members.member_id%TYPE;
    v_issue_id       book_issues.issue_id%TYPE;
    v_res_id         reservations.reservation_id%TYPE;
    v_fine_amt       fines.fine_amount%TYPE;
    v_avail_before   books.available_copies%TYPE;
    v_avail_after    books.available_copies%TYPE;
    v_pass_count     NUMBER := 0;
    v_fail_count     NUMBER := 0;

    PROCEDURE pass(p_name IN VARCHAR2, p_detail IN VARCHAR2 DEFAULT NULL) IS
    BEGIN
        v_pass_count := v_pass_count + 1;
        DBMS_OUTPUT.PUT_LINE('[PASS] ' || p_name || CASE WHEN p_detail IS NOT NULL THEN ' -> ' || p_detail END);
    END;

    PROCEDURE fail(p_name IN VARCHAR2, p_detail IN VARCHAR2) IS
    BEGIN
        v_fail_count := v_fail_count + 1;
        DBMS_OUTPUT.PUT_LINE('[FAIL] ' || p_name || ' -> ' || p_detail);
    END;
BEGIN
    DBMS_OUTPUT.PUT_LINE('=================================================================');
    DBMS_OUTPUT.PUT_LINE('LIBRARY MANAGEMENT SYSTEM - TEST SUITE EXECUTION');
    DBMS_OUTPUT.PUT_LINE('=================================================================');

    -- -------------------------------------------------------------------------
    -- Test 1: Successful book registration
    -- -------------------------------------------------------------------------
    BEGIN
        library_pkg.add_book(
            p_isbn           => '978-9-999-00001-1',
            p_title          => 'Oracle SQL Tuning Test Book',
            p_author         => 'Test Author',
            p_category       => 'Database',
            p_publisher      => 'Tech Press',
            p_published_year => 2024,
            p_total_copies   => 2,
            p_book_id        => v_test_book_id
        );
        pass('Test 01: Successful book registration', 'Created Book ID ' || v_test_book_id);
    EXCEPTION
        WHEN OTHERS THEN fail('Test 01: Successful book registration', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 2: Duplicate book registration
    -- -------------------------------------------------------------------------
    DECLARE
        v_dup_book_id books.book_id%TYPE;
    BEGIN
        library_pkg.add_book(
            p_isbn         => '978-9-999-00001-1',
            p_title        => 'Duplicate Book',
            p_author       => 'Test Author',
            p_category     => 'Database',
            p_total_copies => 1,
            p_book_id      => v_dup_book_id
        );
        fail('Test 02: Duplicate book registration', 'Expected duplicate ISBN error but succeeded.');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20003 THEN
                pass('Test 02: Duplicate book registration', SQLERRM);
            ELSE
                fail('Test 02: Duplicate book registration', 'Unexpected error: ' || SQLERRM);
            END IF;
    END;

    -- -------------------------------------------------------------------------
    -- Test 3: Successful member registration
    -- -------------------------------------------------------------------------
    BEGIN
        library_pkg.register_member(
            p_full_name => 'Kiran Test User',
            p_email     => 'kiran.test@example.com',
            p_phone     => '9998887771',
            p_address   => 'Pune, MH',
            p_member_id => v_test_member_id
        );
        pass('Test 03: Successful member registration', 'Created Member ID ' || v_test_member_id);
    EXCEPTION
        WHEN OTHERS THEN fail('Test 03: Successful member registration', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 4: Duplicate member registration
    -- -------------------------------------------------------------------------
    DECLARE
        v_dup_member_id members.member_id%TYPE;
    BEGIN
        library_pkg.register_member(
            p_full_name => 'Kiran Clone',
            p_email     => 'kiran.test@example.com',
            p_phone     => '9998887772',
            p_member_id => v_dup_member_id
        );
        fail('Test 04: Duplicate member registration', 'Expected duplicate email error but succeeded.');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20011 THEN
                pass('Test 04: Duplicate member registration', SQLERRM);
            ELSE
                fail('Test 04: Duplicate member registration', 'Unexpected error: ' || SQLERRM);
            END IF;
    END;

    -- -------------------------------------------------------------------------
    -- Test 5: Successful book issue (Newly registered member borrows test book)
    -- -------------------------------------------------------------------------
    BEGIN
        library_pkg.issue_book(
            p_member_id => v_test_member_id,
            p_book_id   => v_test_book_id,
            p_issue_id  => v_issue_id
        );
        pass('Test 05: Successful book issue', 'Issue ID ' || v_issue_id);
    EXCEPTION
        WHEN OTHERS THEN fail('Test 05: Successful book issue', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 6: Issuing an unavailable book (Book ID 3 has 0 available copies)
    -- -------------------------------------------------------------------------
    DECLARE
        v_tmp_issue book_issues.issue_id%TYPE;
    BEGIN
        library_pkg.issue_book(
            p_member_id => v_test_member_id,
            p_book_id   => 3,
            p_issue_id  => v_tmp_issue
        );
        fail('Test 06: Issuing an unavailable book', 'Expected error for 0 available copies.');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20023 THEN
                pass('Test 06: Issuing an unavailable book', SQLERRM);
            ELSE
                fail('Test 06: Issuing an unavailable book', 'Unexpected error: ' || SQLERRM);
            END IF;
    END;

    -- -------------------------------------------------------------------------
    -- Test 7: Issuing a book to an inactive member (Member ID 6 is INACTIVE)
    -- -------------------------------------------------------------------------
    DECLARE
        v_tmp_issue book_issues.issue_id%TYPE;
    BEGIN
        library_pkg.issue_book(
            p_member_id => 6,
            p_book_id   => v_test_book_id,
            p_issue_id  => v_tmp_issue
        );
        fail('Test 07: Issuing to inactive member', 'Expected inactive member rejection.');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20021 THEN
                pass('Test 07: Issuing to inactive member', SQLERRM);
            ELSE
                fail('Test 07: Issuing to inactive member', 'Unexpected error: ' || SQLERRM);
            END IF;
    END;

    -- -------------------------------------------------------------------------
    -- Test 8: Exceeding the borrowing limit (Member ID 2 already holds 3 books)
    -- -------------------------------------------------------------------------
    DECLARE
        v_tmp_issue book_issues.issue_id%TYPE;
    BEGIN
        library_pkg.issue_book(
            p_member_id => 2,
            p_book_id   => v_test_book_id,
            p_issue_id  => v_tmp_issue
        );
        fail('Test 08: Exceeding borrowing limit', 'Expected borrow limit error.');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20022 THEN
                pass('Test 08: Exceeding borrowing limit', SQLERRM);
            ELSE
                fail('Test 08: Exceeding borrowing limit', 'Unexpected error: ' || SQLERRM);
            END IF;
    END;

    -- -------------------------------------------------------------------------
    -- Test 9: Successful book return (on time -> fine = 0)
    -- -------------------------------------------------------------------------
    BEGIN
        library_pkg.return_book(
            p_issue_id    => v_issue_id,
            p_return_date => TRUNC(SYSDATE),
            p_fine_amount => v_fine_amt
        );
        IF v_fine_amt = 0 THEN
            pass('Test 09: Successful book return (on time)', 'Fine = ' || v_fine_amt);
        ELSE
            fail('Test 09: Successful book return', 'Expected 0 fine, got ' || v_fine_amt);
        END IF;
    EXCEPTION
        WHEN OTHERS THEN fail('Test 09: Successful book return', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 10: Returning the same book twice
    -- -------------------------------------------------------------------------
    BEGIN
        library_pkg.return_book(
            p_issue_id    => v_issue_id,
            p_return_date => TRUNC(SYSDATE),
            p_fine_amount => v_fine_amt
        );
        fail('Test 10: Returning same book twice', 'Expected already-returned error.');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20031 THEN
                pass('Test 10: Returning same book twice', SQLERRM);
            ELSE
                fail('Test 10: Returning same book twice', 'Unexpected error: ' || SQLERRM);
            END IF;
    END;

    -- -------------------------------------------------------------------------
    -- Test 11: Returning an unknown issue record
    -- -------------------------------------------------------------------------
    BEGIN
        library_pkg.return_book(
            p_issue_id    => 999999,
            p_return_date => TRUNC(SYSDATE),
            p_fine_amount => v_fine_amt
        );
        fail('Test 11: Returning unknown issue record', 'Expected invalid issue ID error.');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20030 THEN
                pass('Test 11: Returning unknown issue record', SQLERRM);
            ELSE
                fail('Test 11: Returning unknown issue record', 'Unexpected error: ' || SQLERRM);
            END IF;
    END;

    -- -------------------------------------------------------------------------
    -- Test 12: Fine calculation for overdue books (Issue ID 8 is 6 days overdue -> 60.00)
    -- -------------------------------------------------------------------------
    BEGIN
        v_fine_amt := library_pkg.calculate_fine(8, TRUNC(SYSDATE));
        IF v_fine_amt = 60 THEN
            pass('Test 12: Overdue fine calculation', 'Issue 8 fine = ' || v_fine_amt);
        ELSE
            fail('Test 12: Overdue fine calculation', 'Expected 60, got ' || v_fine_amt);
        END IF;
    EXCEPTION
        WHEN OTHERS THEN fail('Test 12: Overdue fine calculation', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 13: Fine calculation for books returned on time (Issue ID 1 -> 0)
    -- -------------------------------------------------------------------------
    BEGIN
        v_fine_amt := library_pkg.calculate_fine(1);
        IF v_fine_amt = 0 THEN
            pass('Test 13: On-time fine calculation', 'Issue 1 fine = ' || v_fine_amt);
        ELSE
            fail('Test 13: On-time fine calculation', 'Expected 0, got ' || v_fine_amt);
        END IF;
    EXCEPTION
        WHEN OTHERS THEN fail('Test 13: On-time fine calculation', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 14: Successful book reservation (Book ID 3 has 0 available copies)
    -- -------------------------------------------------------------------------
    BEGIN
        library_pkg.reserve_book(
            p_member_id      => v_test_member_id,
            p_book_id        => 3,
            p_reservation_id => v_res_id
        );
        pass('Test 14: Successful book reservation', 'Reservation ID ' || v_res_id);
    EXCEPTION
        WHEN OTHERS THEN fail('Test 14: Successful book reservation', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 15: Duplicate active reservation
    -- -------------------------------------------------------------------------
    DECLARE
        v_dup_res_id reservations.reservation_id%TYPE;
    BEGIN
        library_pkg.reserve_book(
            p_member_id      => v_test_member_id,
            p_book_id        => 3,
            p_reservation_id => v_dup_res_id
        );
        fail('Test 15: Duplicate active reservation', 'Expected duplicate active reservation error.');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20041 THEN
                pass('Test 15: Duplicate active reservation', SQLERRM);
            ELSE
                fail('Test 15: Duplicate active reservation', 'Unexpected error: ' || SQLERRM);
            END IF;
    END;

    -- -------------------------------------------------------------------------
    -- Test 16: Reservation cancellation
    -- -------------------------------------------------------------------------
    BEGIN
        library_pkg.cancel_reservation(v_res_id);
        pass('Test 16: Reservation cancellation', 'Cancelled Reservation ID ' || v_res_id);
    EXCEPTION
        WHEN OTHERS THEN fail('Test 16: Reservation cancellation', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 17: Transaction rollback verification
    -- -------------------------------------------------------------------------
    BEGIN
        SELECT available_copies INTO v_avail_before FROM books WHERE book_id = v_test_book_id;

        UPDATE books
        SET available_copies = available_copies - 1
        WHERE book_id = v_test_book_id;

        ROLLBACK; -- Undo uncommitted change

        SELECT available_copies INTO v_avail_after FROM books WHERE book_id = v_test_book_id;

        IF v_avail_before = v_avail_after THEN
            pass('Test 17: Transaction rollback', 'Available copies preserved at ' || v_avail_after);
        ELSE
            fail('Test 17: Transaction rollback', 'Available copies changed after ROLLBACK.');
        END IF;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            fail('Test 17: Transaction rollback', SQLERRM);
    END;

    -- -------------------------------------------------------------------------
    -- Test 18: Last available copy protection (Book ID 2 starts with 1 copy)
    --   First issue takes the last copy (1 -> 0); second immediate attempt is
    --   blocked with ORA-20023 because SELECT FOR UPDATE serializes stock updates.
    -- -------------------------------------------------------------------------
    DECLARE
        v_last_issue_1 book_issues.issue_id%TYPE;
        v_last_issue_2 book_issues.issue_id%TYPE;
        v_dummy_fine   fines.fine_amount%TYPE;
    BEGIN
        library_pkg.issue_book(p_member_id => 5, p_book_id => 2, p_issue_id => v_last_issue_1);

        BEGIN
            library_pkg.issue_book(p_member_id => v_test_member_id, p_book_id => 2, p_issue_id => v_last_issue_2);
            fail('Test 18: Last-copy protection', 'Second issue unexpectedly succeeded.');
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE = -20023 THEN
                    pass('Test 18: Last-copy protection', 'First got Issue ' || v_last_issue_1 || '; second blocked (' || SQLERRM || ')');
                ELSE
                    fail('Test 18: Last-copy protection', 'Unexpected error: ' || SQLERRM);
                END IF;
        END;

        -- Restore Book 2 back to 1 available copy
        library_pkg.return_book(v_last_issue_1, TRUNC(SYSDATE), v_dummy_fine);
    EXCEPTION
        WHEN OTHERS THEN
            fail('Test 18: Last-copy protection', SQLERRM);
    END;

    DBMS_OUTPUT.PUT_LINE('=================================================================');
    DBMS_OUTPUT.PUT_LINE('TEST SUMMARY: PASSED = ' || v_pass_count || ' | FAILED = ' || v_fail_count);
    DBMS_OUTPUT.PUT_LINE('=================================================================');
END;
/

-- Inspect audit entries captured by triggers during the test run
SELECT audit_id, table_name, record_id, action_type, old_value, new_value, changed_by
FROM audit_log
ORDER BY audit_id DESC
FETCH FIRST 15 ROWS ONLY;

/*
--------------------------------------------------------------------------------
MANUAL TWO-SESSION CONCURRENCY DEMO (Test 18 with 2 SQL Developer / SQL*Plus Tabs)
--------------------------------------------------------------------------------
To observe SELECT ... FOR UPDATE blocking live across two sessions:

-- SESSION A:
DECLARE
    v_avail books.available_copies%TYPE;
BEGIN
    SELECT available_copies INTO v_avail FROM books WHERE book_id = 2 FOR UPDATE;
    DBMS_OUTPUT.PUT_LINE('Session A locked Book 2. Available = ' || v_avail);
    -- Do NOT commit yet! Switch to Session B now.
END;
/

-- SESSION B (while Session A has not committed):
DECLARE
    v_issue_id book_issues.issue_id%TYPE;
BEGIN
    -- This will WAIT until Session A commits or rolls back!
    library_pkg.issue_book(p_member_id => 5, p_book_id => 2, p_issue_id => v_issue_id);
END;
/

-- SESSION A (finish):
UPDATE books SET available_copies = available_copies - 1 WHERE book_id = 2;
COMMIT;
-- Immediately, Session B unblocks, reads available_copies = 0, and cleanly raises ORA-20023!
--------------------------------------------------------------------------------
*/

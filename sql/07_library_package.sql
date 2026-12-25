-- =============================================================================
-- File:        07_library_package.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Section:     5 - PL/SQL Package (library_pkg)
-- Description: Organizes core library operations into a single cohesive PL/SQL
--              package (specification + body) using private helper procedures.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

-- -----------------------------------------------------------------------------
-- 1. Package Specification
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE library_pkg AS

    PROCEDURE add_book (
        p_isbn           IN  books.isbn%TYPE,
        p_title          IN  books.title%TYPE,
        p_author         IN  books.author%TYPE,
        p_category       IN  books.category%TYPE,
        p_publisher      IN  books.publisher%TYPE      DEFAULT NULL,
        p_published_year IN  books.published_year%TYPE DEFAULT NULL,
        p_total_copies   IN  books.total_copies%TYPE   DEFAULT 1,
        p_book_id        OUT books.book_id%TYPE
    );

    PROCEDURE update_book (
        p_book_id        IN books.book_id%TYPE,
        p_title          IN books.title%TYPE          DEFAULT NULL,
        p_author         IN books.author%TYPE         DEFAULT NULL,
        p_category       IN books.category%TYPE       DEFAULT NULL,
        p_publisher      IN books.publisher%TYPE      DEFAULT NULL,
        p_published_year IN books.published_year%TYPE DEFAULT NULL,
        p_total_copies   IN books.total_copies%TYPE   DEFAULT NULL
    );

    PROCEDURE register_member (
        p_full_name IN  members.full_name%TYPE,
        p_email     IN  members.email%TYPE,
        p_phone     IN  members.phone%TYPE,
        p_address   IN  members.address%TYPE   DEFAULT NULL,
        p_member_id OUT members.member_id%TYPE
    );

    PROCEDURE issue_book (
        p_member_id IN  members.member_id%TYPE,
        p_book_id   IN  books.book_id%TYPE,
        p_issue_id  OUT book_issues.issue_id%TYPE
    );

    PROCEDURE return_book (
        p_issue_id    IN  book_issues.issue_id%TYPE,
        p_return_date IN  DATE DEFAULT TRUNC(SYSDATE),
        p_fine_amount OUT fines.fine_amount%TYPE
    );

    FUNCTION calculate_fine (
        p_issue_id   IN book_issues.issue_id%TYPE,
        p_as_of_date IN DATE DEFAULT NULL
    ) RETURN NUMBER;

    PROCEDURE reserve_book (
        p_member_id      IN  members.member_id%TYPE,
        p_book_id        IN  books.book_id%TYPE,
        p_reservation_id OUT reservations.reservation_id%TYPE
    );

    PROCEDURE cancel_reservation (
        p_reservation_id IN reservations.reservation_id%TYPE
    );

    FUNCTION get_available_books (
        p_category IN books.category%TYPE DEFAULT NULL
    ) RETURN SYS_REFCURSOR;

END library_pkg;
/

-- -----------------------------------------------------------------------------
-- 2. Package Body (with Private Helpers)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE BODY library_pkg AS

    -- Private helper: fetch library configuration row
    PROCEDURE get_settings (
        p_settings OUT library_settings%ROWTYPE
    ) IS
    BEGIN
        SELECT *
        INTO p_settings
        FROM library_settings
        WHERE setting_id = 1;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20000, 'Library settings row (setting_id = 1) is missing.');
    END get_settings;

    -- Private helper: lock member row and ensure ACTIVE status
    PROCEDURE validate_active_member (
        p_member_id   IN  members.member_id%TYPE,
        p_lock_row    IN  BOOLEAN DEFAULT FALSE,
        p_member_name OUT members.full_name%TYPE
    ) IS
        v_status members.status%TYPE;
    BEGIN
        IF p_lock_row THEN
            SELECT full_name, status
            INTO p_member_name, v_status
            FROM members
            WHERE member_id = p_member_id
            FOR UPDATE;
        ELSE
            SELECT full_name, status
            INTO p_member_name, v_status
            FROM members
            WHERE member_id = p_member_id;
        END IF;

        IF v_status <> 'ACTIVE' THEN
            RAISE_APPLICATION_ERROR(
                -20021,
                'Member "' || p_member_name || '" (ID ' || p_member_id || ') is ' ||
                v_status || ' and cannot perform this operation.'
            );
        END IF;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20012, 'Member ID ' || p_member_id || ' does not exist.');
    END validate_active_member;

    -- Private helper: fulfill the earliest active reservation when a book returns
    PROCEDURE fulfill_next_reservation (
        p_book_id  IN books.book_id%TYPE,
        p_issue_id IN book_issues.issue_id%TYPE,
        p_eff_date IN DATE
    ) IS
        v_res_id    reservations.reservation_id%TYPE;
        v_member_id reservations.member_id%TYPE;
    BEGIN
        SELECT reservation_id, member_id
        INTO v_res_id, v_member_id
        FROM reservations
        WHERE book_id = p_book_id
          AND status  = 'ACTIVE'
        ORDER BY reservation_date ASC, reservation_id ASC
        FETCH FIRST 1 ROW ONLY;

        UPDATE reservations
        SET status         = 'FULFILLED',
            processed_date = p_eff_date,
            remarks        = 'Allocated upon return of issue ID ' || p_issue_id
        WHERE reservation_id = v_res_id;

        DBMS_OUTPUT.PUT_LINE(
            'Reservation ID ' || v_res_id || ' for Member ID ' || v_member_id || ' marked FULFILLED.'
        );
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            NULL;
    END fulfill_next_reservation;

    -- -------------------------------------------------------------------------
    -- Public Subprograms
    -- -------------------------------------------------------------------------
    PROCEDURE add_book (
        p_isbn           IN  books.isbn%TYPE,
        p_title          IN  books.title%TYPE,
        p_author         IN  books.author%TYPE,
        p_category       IN  books.category%TYPE,
        p_publisher      IN  books.publisher%TYPE      DEFAULT NULL,
        p_published_year IN  books.published_year%TYPE DEFAULT NULL,
        p_total_copies   IN  books.total_copies%TYPE   DEFAULT 1,
        p_book_id        OUT books.book_id%TYPE
    ) IS
        v_dup_count NUMBER;
    BEGIN
        IF TRIM(p_isbn) IS NULL OR TRIM(p_title) IS NULL OR TRIM(p_author) IS NULL OR TRIM(p_category) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20001, 'ISBN, title, author, and category are mandatory.');
        END IF;

        IF p_total_copies IS NULL OR p_total_copies < 1 THEN
            RAISE_APPLICATION_ERROR(-20002, 'Total copies must be at least 1.');
        END IF;

        SELECT COUNT(*) INTO v_dup_count
        FROM books
        WHERE UPPER(TRIM(isbn)) = UPPER(TRIM(p_isbn));

        IF v_dup_count > 0 THEN
            RAISE_APPLICATION_ERROR(-20003, 'A book with ISBN "' || p_isbn || '" already exists.');
        END IF;

        INSERT INTO books (
            isbn, title, author, category, publisher,
            published_year, total_copies, available_copies, created_at
        ) VALUES (
            TRIM(p_isbn), TRIM(p_title), TRIM(p_author), TRIM(p_category), TRIM(p_publisher),
            p_published_year, p_total_copies, p_total_copies, SYSDATE
        )
        RETURNING book_id INTO p_book_id;

        COMMIT;
    EXCEPTION
        WHEN DUP_VAL_ON_INDEX THEN
            ROLLBACK;
            RAISE_APPLICATION_ERROR(-20003, 'Duplicate ISBN detected: ' || p_isbn);
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END add_book;

    PROCEDURE update_book (
        p_book_id        IN books.book_id%TYPE,
        p_title          IN books.title%TYPE          DEFAULT NULL,
        p_author         IN books.author%TYPE         DEFAULT NULL,
        p_category       IN books.category%TYPE       DEFAULT NULL,
        p_publisher      IN books.publisher%TYPE      DEFAULT NULL,
        p_published_year IN books.published_year%TYPE DEFAULT NULL,
        p_total_copies   IN books.total_copies%TYPE   DEFAULT NULL
    ) IS
        v_old_total     books.total_copies%TYPE;
        v_old_avail     books.available_copies%TYPE;
        v_issued_copies NUMBER;
        v_new_total     books.total_copies%TYPE;
    BEGIN
        SELECT total_copies, available_copies
        INTO v_old_total, v_old_avail
        FROM books
        WHERE book_id = p_book_id
        FOR UPDATE;

        v_issued_copies := v_old_total - v_old_avail;
        v_new_total     := NVL(p_total_copies, v_old_total);

        IF v_new_total < v_issued_copies THEN
            RAISE_APPLICATION_ERROR(
                -20004,
                'Cannot set total_copies to ' || v_new_total ||
                '; ' || v_issued_copies || ' copies are currently issued.'
            );
        END IF;

        UPDATE books
        SET title            = NVL(TRIM(p_title), title),
            author           = NVL(TRIM(p_author), author),
            category         = NVL(TRIM(p_category), category),
            publisher        = NVL(TRIM(p_publisher), publisher),
            published_year   = NVL(p_published_year, published_year),
            total_copies     = v_new_total,
            available_copies = v_new_total - v_issued_copies,
            updated_at       = SYSDATE
        WHERE book_id = p_book_id;

        COMMIT;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK;
            RAISE_APPLICATION_ERROR(-20005, 'Book ID ' || p_book_id || ' not found.');
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END update_book;

    PROCEDURE register_member (
        p_full_name IN  members.full_name%TYPE,
        p_email     IN  members.email%TYPE,
        p_phone     IN  members.phone%TYPE,
        p_address   IN  members.address%TYPE   DEFAULT NULL,
        p_member_id OUT members.member_id%TYPE
    ) IS
        v_dup_count NUMBER;
    BEGIN
        IF TRIM(p_full_name) IS NULL OR TRIM(p_email) IS NULL OR TRIM(p_phone) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20010, 'Full name, email, and phone are mandatory.');
        END IF;

        SELECT COUNT(*) INTO v_dup_count
        FROM members
        WHERE LOWER(TRIM(email)) = LOWER(TRIM(p_email))
           OR TRIM(phone) = TRIM(p_phone);

        IF v_dup_count > 0 THEN
            RAISE_APPLICATION_ERROR(-20011, 'Duplicate membership details (email or phone already exists).');
        END IF;

        INSERT INTO members (
            full_name, email, phone, address, membership_date, status, created_at
        ) VALUES (
            TRIM(p_full_name), LOWER(TRIM(p_email)), TRIM(p_phone), TRIM(p_address),
            TRUNC(SYSDATE), 'ACTIVE', SYSDATE
        )
        RETURNING member_id INTO p_member_id;

        COMMIT;
    EXCEPTION
        WHEN DUP_VAL_ON_INDEX THEN
            ROLLBACK;
            RAISE_APPLICATION_ERROR(-20011, 'Duplicate email or phone number detected.');
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END register_member;

    PROCEDURE issue_book (
        p_member_id IN  members.member_id%TYPE,
        p_book_id   IN  books.book_id%TYPE,
        p_issue_id  OUT book_issues.issue_id%TYPE
    ) IS
        v_settings      library_settings%ROWTYPE;
        v_member_name   members.full_name%TYPE;
        v_book_title    books.title%TYPE;
        v_avail_copies  books.available_copies%TYPE;
        v_active_issues NUMBER;
        v_due_date      DATE;
    BEGIN
        get_settings(v_settings);
        validate_active_member(p_member_id, TRUE, v_member_name);

        SELECT COUNT(*) INTO v_active_issues
        FROM book_issues
        WHERE member_id = p_member_id
          AND status = 'ISSUED';

        IF v_active_issues >= v_settings.max_borrow_limit THEN
            RAISE_APPLICATION_ERROR(
                -20022,
                'Borrowing limit reached for "' || v_member_name || '" (' ||
                v_active_issues || '/' || v_settings.max_borrow_limit || ').'
            );
        END IF;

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

        IF v_avail_copies <= 0 THEN
            RAISE_APPLICATION_ERROR(-20023, 'Book "' || v_book_title || '" has 0 available copies.');
        END IF;

        v_due_date := TRUNC(SYSDATE) + v_settings.loan_period_days;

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

        UPDATE reservations
        SET status         = 'FULFILLED',
            processed_date = TRUNC(SYSDATE),
            remarks        = 'Fulfilled upon issue ID ' || p_issue_id
        WHERE book_id   = p_book_id
          AND member_id = p_member_id
          AND status    = 'ACTIVE';

        COMMIT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END issue_book;

    FUNCTION calculate_fine (
        p_issue_id   IN book_issues.issue_id%TYPE,
        p_as_of_date IN DATE DEFAULT NULL
    ) RETURN NUMBER IS
        v_due_date       book_issues.due_date%TYPE;
        v_return_date    book_issues.return_date%TYPE;
        v_settings       library_settings%ROWTYPE;
        v_effective_date DATE;
        v_overdue_days   NUMBER;
    BEGIN
        SELECT due_date, return_date
        INTO v_due_date, v_return_date
        FROM book_issues
        WHERE issue_id = p_issue_id;

        get_settings(v_settings);

        v_effective_date := TRUNC(NVL(v_return_date, NVL(p_as_of_date, SYSDATE)));
        v_overdue_days   := GREATEST(0, v_effective_date - TRUNC(v_due_date));

        RETURN ROUND(v_overdue_days * v_settings.fine_per_day, 2);
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20030, 'Invalid issue_id: ' || p_issue_id || ' does not exist.');
    END calculate_fine;

    PROCEDURE return_book (
        p_issue_id    IN  book_issues.issue_id%TYPE,
        p_return_date IN  DATE DEFAULT TRUNC(SYSDATE),
        p_fine_amount OUT fines.fine_amount%TYPE
    ) IS
        v_book_id      book_issues.book_id%TYPE;
        v_member_id    book_issues.member_id%TYPE;
        v_issue_date   book_issues.issue_date%TYPE;
        v_due_date     book_issues.due_date%TYPE;
        v_status       book_issues.status%TYPE;
        v_eff_return   DATE := TRUNC(NVL(p_return_date, SYSDATE));
        v_overdue_days NUMBER;
    BEGIN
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

        IF v_status = 'RETURNED' THEN
            RAISE_APPLICATION_ERROR(-20031, 'Issue ID ' || p_issue_id || ' has already been returned.');
        END IF;

        IF v_eff_return < TRUNC(v_issue_date) THEN
            RAISE_APPLICATION_ERROR(-20032, 'Return date cannot be earlier than issue date.');
        END IF;

        UPDATE books
        SET available_copies = available_copies + 1,
            updated_at       = SYSDATE
        WHERE book_id = v_book_id;

        UPDATE book_issues
        SET return_date = v_eff_return,
            status      = 'RETURNED'
        WHERE issue_id = p_issue_id;

        v_overdue_days := GREATEST(0, v_eff_return - TRUNC(v_due_date));
        p_fine_amount  := calculate_fine(p_issue_id, v_eff_return);

        IF v_overdue_days > 0 AND p_fine_amount > 0 THEN
            INSERT INTO fines (
                issue_id, member_id, overdue_days, fine_amount, paid_status, fine_date, paid_date
            ) VALUES (
                p_issue_id, v_member_id, v_overdue_days, p_fine_amount, 'UNPAID', v_eff_return, NULL
            );
        END IF;

        fulfill_next_reservation(v_book_id, p_issue_id, v_eff_return);

        COMMIT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END return_book;

    PROCEDURE reserve_book (
        p_member_id      IN  members.member_id%TYPE,
        p_book_id        IN  books.book_id%TYPE,
        p_reservation_id OUT reservations.reservation_id%TYPE
    ) IS
        v_settings     library_settings%ROWTYPE;
        v_member_name  members.full_name%TYPE;
        v_book_title   books.title%TYPE;
        v_avail_copies books.available_copies%TYPE;
        v_dup_cnt      NUMBER;
        v_active_cnt   NUMBER;
    BEGIN
        get_settings(v_settings);
        validate_active_member(p_member_id, FALSE, v_member_name);

        BEGIN
            SELECT title, available_copies
            INTO v_book_title, v_avail_copies
            FROM books
            WHERE book_id = p_book_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20005, 'Book ID ' || p_book_id || ' does not exist.');
        END;

        IF v_avail_copies > 0 THEN
            RAISE_APPLICATION_ERROR(-20040, 'Book "' || v_book_title || '" is available; borrow it directly.');
        END IF;

        SELECT COUNT(*) INTO v_dup_cnt
        FROM reservations
        WHERE member_id = p_member_id
          AND book_id   = p_book_id
          AND status    = 'ACTIVE';

        IF v_dup_cnt > 0 THEN
            RAISE_APPLICATION_ERROR(-20041, 'Member already has an ACTIVE reservation for this book.');
        END IF;

        SELECT COUNT(*) INTO v_active_cnt
        FROM reservations
        WHERE member_id = p_member_id
          AND status    = 'ACTIVE';

        IF v_active_cnt >= v_settings.max_reservations THEN
            RAISE_APPLICATION_ERROR(-20042, 'Maximum active reservation limit reached.');
        END IF;

        INSERT INTO reservations (
            book_id, member_id, reservation_date, status, processed_date, remarks
        ) VALUES (
            p_book_id, p_member_id, TRUNC(SYSDATE), 'ACTIVE', NULL, 'Queued via library_pkg'
        )
        RETURNING reservation_id INTO p_reservation_id;

        COMMIT;
    EXCEPTION
        WHEN DUP_VAL_ON_INDEX THEN
            ROLLBACK;
            RAISE_APPLICATION_ERROR(-20041, 'Duplicate active reservation detected.');
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END reserve_book;

    PROCEDURE cancel_reservation (
        p_reservation_id IN reservations.reservation_id%TYPE
    ) IS
        v_status reservations.status%TYPE;
    BEGIN
        SELECT status INTO v_status
        FROM reservations
        WHERE reservation_id = p_reservation_id
        FOR UPDATE;

        IF v_status <> 'ACTIVE' THEN
            RAISE_APPLICATION_ERROR(-20043, 'Only ACTIVE reservations can be cancelled.');
        END IF;

        UPDATE reservations
        SET status         = 'CANCELLED',
            processed_date = TRUNC(SYSDATE),
            remarks        = 'Cancelled via library_pkg'
        WHERE reservation_id = p_reservation_id;

        COMMIT;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK;
            RAISE_APPLICATION_ERROR(-20044, 'Reservation ID ' || p_reservation_id || ' does not exist.');
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END cancel_reservation;

    FUNCTION get_available_books (
        p_category IN books.category%TYPE DEFAULT NULL
    ) RETURN SYS_REFCURSOR IS
        v_rc SYS_REFCURSOR;
    BEGIN
        OPEN v_rc FOR
            SELECT book_id, isbn, title, author, category, available_copies, total_copies
            FROM books
            WHERE available_copies > 0
              AND (p_category IS NULL OR UPPER(category) = UPPER(TRIM(p_category)))
            ORDER BY category, title;
        RETURN v_rc;
    END get_available_books;

END library_pkg;
/

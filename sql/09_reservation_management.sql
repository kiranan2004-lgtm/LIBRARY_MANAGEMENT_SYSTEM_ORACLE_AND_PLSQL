-- =============================================================================
-- File:        09_reservation_management.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      6 - Book Reservation
-- Description: Procedures to reserve unavailable books, prevent duplicate active
--              reservations, process reservations when books become available,
--              and cancel active reservations.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

-- -----------------------------------------------------------------------------
-- 1. Reserve an Unavailable Book
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE reserve_book (
    p_member_id      IN  members.member_id%TYPE,
    p_book_id        IN  books.book_id%TYPE,
    p_reservation_id OUT reservations.reservation_id%TYPE
) IS
    v_member_status    members.status%TYPE;
    v_book_title       books.title%TYPE;
    v_avail_copies     books.available_copies%TYPE;
    v_max_reservations library_settings.max_reservations%TYPE;
    v_member_res_cnt   NUMBER;
    v_dup_res_cnt      NUMBER;
BEGIN
    SELECT max_reservations
    INTO v_max_reservations
    FROM library_settings
    WHERE setting_id = 1;

    -- Validate member
    BEGIN
        SELECT status INTO v_member_status
        FROM members
        WHERE member_id = p_member_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20012, 'Member ID ' || p_member_id || ' does not exist.');
    END;

    IF v_member_status <> 'ACTIVE' THEN
        RAISE_APPLICATION_ERROR(-20021, 'Inactive or suspended members cannot place reservations.');
    END IF;

    -- Validate book
    BEGIN
        SELECT title, available_copies
        INTO v_book_title, v_avail_copies
        FROM books
        WHERE book_id = p_book_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20005, 'Book ID ' || p_book_id || ' does not exist.');
    END;

    -- Only allow reservation when no copies are currently available
    IF v_avail_copies > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20040,
            'Book "' || v_book_title || '" currently has ' || v_avail_copies ||
            ' available copy/copies. Please issue it directly instead of reserving.'
        );
    END IF;

    -- Prevent duplicate active reservation by same member for same book
    SELECT COUNT(*)
    INTO v_dup_res_cnt
    FROM reservations
    WHERE member_id = p_member_id
      AND book_id   = p_book_id
      AND status    = 'ACTIVE';

    IF v_dup_res_cnt > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20041,
            'Member ID ' || p_member_id || ' already has an ACTIVE reservation for "' || v_book_title || '".'
        );
    END IF;

    -- Enforce max active reservations per member
    SELECT COUNT(*)
    INTO v_member_res_cnt
    FROM reservations
    WHERE member_id = p_member_id
      AND status    = 'ACTIVE';

    IF v_member_res_cnt >= v_max_reservations THEN
        RAISE_APPLICATION_ERROR(
            -20042,
            'Member ID ' || p_member_id || ' has reached the maximum active reservation limit (' ||
            v_max_reservations || ').'
        );
    END IF;

    INSERT INTO reservations (
        book_id, member_id, reservation_date, status, processed_date, remarks
    ) VALUES (
        p_book_id, p_member_id, TRUNC(SYSDATE), 'ACTIVE', NULL, 'Queued for next available copy'
    )
    RETURNING reservation_id INTO p_reservation_id;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE(
        'Reservation created. Reservation ID: ' || p_reservation_id ||
        ' | Book: ' || v_book_title || ' | Member ID: ' || p_member_id
    );
EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20041, 'Duplicate active reservation detected for this member and book.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END reserve_book;
/

-- -----------------------------------------------------------------------------
-- 2. Cancel an Active Reservation
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE cancel_reservation (
    p_reservation_id IN reservations.reservation_id%TYPE
) IS
    v_status reservations.status%TYPE;
BEGIN
    SELECT status
    INTO v_status
    FROM reservations
    WHERE reservation_id = p_reservation_id
    FOR UPDATE;

    IF v_status <> 'ACTIVE' THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(
            -20043,
            'Reservation ID ' || p_reservation_id || ' cannot be cancelled because its status is ' || v_status || '.'
        );
    END IF;

    UPDATE reservations
    SET status         = 'CANCELLED',
        processed_date = TRUNC(SYSDATE),
        remarks        = 'Cancelled by member'
    WHERE reservation_id = p_reservation_id;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Reservation ID ' || p_reservation_id || ' cancelled successfully.');
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20044, 'Reservation ID ' || p_reservation_id || ' does not exist.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END cancel_reservation;
/

-- -----------------------------------------------------------------------------
-- 3. Process Next Waiting Reservation for a Book
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE process_next_reservation (
    p_book_id IN books.book_id%TYPE
) IS
    v_avail_copies books.available_copies%TYPE;
    v_res_id       reservations.reservation_id%TYPE;
    v_member_id    reservations.member_id%TYPE;
BEGIN
    SELECT available_copies
    INTO v_avail_copies
    FROM books
    WHERE book_id = p_book_id
    FOR UPDATE;

    IF v_avail_copies <= 0 THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('No copies available yet for Book ID ' || p_book_id || '.');
        RETURN;
    END IF;

    SELECT reservation_id, member_id
    INTO v_res_id, v_member_id
    FROM reservations
    WHERE book_id = p_book_id
      AND status  = 'ACTIVE'
    ORDER BY reservation_date ASC, reservation_id ASC
    FETCH FIRST 1 ROW ONLY;

    UPDATE reservations
    SET status         = 'FULFILLED',
        processed_date = TRUNC(SYSDATE),
        remarks        = 'Processed automatically because book copy is available'
    WHERE reservation_id = v_res_id;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE(
        'Processed Reservation ID ' || v_res_id || ' for Member ID ' || v_member_id ||
        ' (Book ID ' || p_book_id || ').'
    );
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('No active reservations found for Book ID ' || p_book_id || '.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END process_next_reservation;
/

-- -----------------------------------------------------------------------------
-- 4. Active Reservation Queue Report
-- -----------------------------------------------------------------------------
SELECT
    r.reservation_id,
    b.title AS book_title,
    m.full_name AS member_name,
    r.reservation_date,
    r.status,
    ROW_NUMBER() OVER (
        PARTITION BY r.book_id
        ORDER BY r.reservation_date, r.reservation_id
    ) AS queue_position
FROM reservations r
JOIN books   b ON b.book_id   = r.book_id
JOIN members m ON m.member_id = r.member_id
WHERE r.status = 'ACTIVE'
ORDER BY b.title, queue_position;

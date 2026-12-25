-- =============================================================================
-- File:        03_member_management.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      2 - Member Management
-- Description: Procedures and queries to register members, update member info,
--              view member details, deactivate/reactivate members, and prevent
--              duplicate email/phone registrations.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

-- -----------------------------------------------------------------------------
-- 1. Register a New Library Member
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE register_member (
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

    SELECT COUNT(*)
    INTO v_dup_count
    FROM members
    WHERE LOWER(TRIM(email)) = LOWER(TRIM(p_email))
       OR TRIM(phone) = TRIM(p_phone);

    IF v_dup_count > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20011,
            'Duplicate membership details: email "' || p_email || '" or phone "' || p_phone || '" is already registered.'
        );
    END IF;

    INSERT INTO members (
        full_name, email, phone, address, membership_date, status, created_at
    ) VALUES (
        TRIM(p_full_name), LOWER(TRIM(p_email)), TRIM(p_phone), TRIM(p_address),
        TRUNC(SYSDATE), 'ACTIVE', SYSDATE
    )
    RETURNING member_id INTO p_member_id;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Member registered successfully. Member ID: ' || p_member_id || ' | Name: ' || p_full_name);
EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20011, 'Duplicate email or phone number detected.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END register_member;
/

-- -----------------------------------------------------------------------------
-- 2. Update Existing Member Information
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE update_member (
    p_member_id IN members.member_id%TYPE,
    p_full_name IN members.full_name%TYPE DEFAULT NULL,
    p_email     IN members.email%TYPE     DEFAULT NULL,
    p_phone     IN members.phone%TYPE     DEFAULT NULL,
    p_address   IN members.address%TYPE   DEFAULT NULL
) IS
    v_exists NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_exists
    FROM members
    WHERE member_id = p_member_id;

    IF v_exists = 0 THEN
        RAISE_APPLICATION_ERROR(-20012, 'Member ID ' || p_member_id || ' not found.');
    END IF;

    UPDATE members
    SET full_name  = NVL(TRIM(p_full_name), full_name),
        email      = NVL(LOWER(TRIM(p_email)), email),
        phone      = NVL(TRIM(p_phone), phone),
        address    = NVL(TRIM(p_address), address),
        updated_at = SYSDATE
    WHERE member_id = p_member_id;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Member ID ' || p_member_id || ' updated successfully.');
EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20011, 'Update failed: email or phone already belongs to another member.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END update_member;
/

-- -----------------------------------------------------------------------------
-- 3. Deactivate a Member (Prevents Future Borrowing)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE deactivate_member (
    p_member_id IN members.member_id%TYPE
) IS
    v_status       members.status%TYPE;
    v_active_loans NUMBER;
BEGIN
    SELECT status
    INTO v_status
    FROM members
    WHERE member_id = p_member_id
    FOR UPDATE;

    IF v_status = 'INACTIVE' THEN
        DBMS_OUTPUT.PUT_LINE('Member ID ' || p_member_id || ' is already INACTIVE.');
        ROLLBACK;
        RETURN;
    END IF;

    SELECT COUNT(*)
    INTO v_active_loans
    FROM book_issues
    WHERE member_id = p_member_id
      AND status = 'ISSUED';

    UPDATE members
    SET status     = 'INACTIVE',
        updated_at = SYSDATE
    WHERE member_id = p_member_id;

    COMMIT;

    IF v_active_loans > 0 THEN
        DBMS_OUTPUT.PUT_LINE(
            'Member ID ' || p_member_id || ' deactivated. Note: ' || v_active_loans ||
            ' book(s) still need to be returned; new borrowing is blocked.'
        );
    ELSE
        DBMS_OUTPUT.PUT_LINE('Member ID ' || p_member_id || ' deactivated successfully.');
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20012, 'Member ID ' || p_member_id || ' not found.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END deactivate_member;
/

-- -----------------------------------------------------------------------------
-- 4. View Member Details (Summary Procedure + SQL Query)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE view_member_details (
    p_member_id IN members.member_id%TYPE
) IS
    v_member       members%ROWTYPE;
    v_active_loans NUMBER;
    v_unpaid_fines NUMBER(10, 2);
BEGIN
    SELECT * INTO v_member
    FROM members
    WHERE member_id = p_member_id;

    SELECT COUNT(*) INTO v_active_loans
    FROM book_issues
    WHERE member_id = p_member_id AND status = 'ISSUED';

    SELECT NVL(SUM(fine_amount), 0) INTO v_unpaid_fines
    FROM fines
    WHERE member_id = p_member_id AND paid_status = 'UNPAID';

    DBMS_OUTPUT.PUT_LINE('----------------------------------------');
    DBMS_OUTPUT.PUT_LINE('Member ID      : ' || v_member.member_id);
    DBMS_OUTPUT.PUT_LINE('Full Name      : ' || v_member.full_name);
    DBMS_OUTPUT.PUT_LINE('Email          : ' || v_member.email);
    DBMS_OUTPUT.PUT_LINE('Phone          : ' || v_member.phone);
    DBMS_OUTPUT.PUT_LINE('Status         : ' || v_member.status);
    DBMS_OUTPUT.PUT_LINE('Joined On      : ' || TO_CHAR(v_member.membership_date, 'YYYY-MM-DD'));
    DBMS_OUTPUT.PUT_LINE('Active Loans   : ' || v_active_loans);
    DBMS_OUTPUT.PUT_LINE('Unpaid Fines   : ' || TO_CHAR(v_unpaid_fines, '999,990.00'));
    DBMS_OUTPUT.PUT_LINE('----------------------------------------');
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20012, 'Member ID ' || p_member_id || ' not found.');
END view_member_details;
/

-- Directory view of all members with active loan counts and unpaid fines
SELECT
    m.member_id,
    m.full_name,
    m.email,
    m.phone,
    m.status,
    COUNT(CASE WHEN bi.status = 'ISSUED' THEN 1 END) AS active_books_held,
    NVL(SUM(CASE WHEN f.paid_status = 'UNPAID' THEN f.fine_amount ELSE 0 END), 0) AS unpaid_fine_total
FROM members m
LEFT JOIN book_issues bi ON bi.member_id = m.member_id
LEFT JOIN fines f        ON f.issue_id   = bi.issue_id
GROUP BY m.member_id, m.full_name, m.email, m.phone, m.status
ORDER BY m.member_id;

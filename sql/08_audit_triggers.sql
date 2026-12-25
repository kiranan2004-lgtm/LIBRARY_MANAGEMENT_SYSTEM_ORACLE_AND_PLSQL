-- =============================================================================
-- File:        08_audit_triggers.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      8 - Audit Management
-- Description: Creates row-level AFTER triggers on BOOKS, MEMBERS, and
--              BOOK_ISSUES to log additions, updates, member status changes,
--              book issues, and book returns into AUDIT_LOG with OLD/NEW values.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

-- -----------------------------------------------------------------------------
-- 1. Trigger on BOOKS: logs INSERT, UPDATE, and DELETE
-- -----------------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_audit_books
AFTER INSERT OR UPDATE OR DELETE ON books
FOR EACH ROW
DECLARE
    v_action  audit_log.action_type%TYPE;
    v_old_val audit_log.old_value%TYPE;
    v_new_val audit_log.new_value%TYPE;
    v_rec_id  audit_log.record_id%TYPE;
BEGIN
    IF INSERTING THEN
        v_action  := 'INSERT';
        v_rec_id  := :NEW.book_id;
        v_old_val := NULL;
        v_new_val := 'ISBN=' || :NEW.isbn ||
                     ', Title=' || :NEW.title ||
                     ', Total=' || :NEW.total_copies ||
                     ', Avail=' || :NEW.available_copies;
    ELSIF UPDATING THEN
        v_action  := 'UPDATE';
        v_rec_id  := :NEW.book_id;
        v_old_val := 'Title=' || :OLD.title ||
                     ', Total=' || :OLD.total_copies ||
                     ', Avail=' || :OLD.available_copies;
        v_new_val := 'Title=' || :NEW.title ||
                     ', Total=' || :NEW.total_copies ||
                     ', Avail=' || :NEW.available_copies;
    ELSIF DELETING THEN
        v_action  := 'DELETE';
        v_rec_id  := :OLD.book_id;
        v_old_val := 'ISBN=' || :OLD.isbn || ', Title=' || :OLD.title;
        v_new_val := NULL;
    END IF;

    INSERT INTO audit_log (
        table_name, record_id, action_type, old_value, new_value
    ) VALUES (
        'BOOKS', v_rec_id, v_action, v_old_val, v_new_val
    );
END;
/

-- -----------------------------------------------------------------------------
-- 2. Trigger on MEMBERS: logs new member inserts and member status changes
-- -----------------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_audit_members
AFTER INSERT OR UPDATE OF status ON members
FOR EACH ROW
BEGIN
    IF INSERTING THEN
        INSERT INTO audit_log (
            table_name, record_id, action_type, old_value, new_value
        ) VALUES (
            'MEMBERS',
            :NEW.member_id,
            'INSERT',
            NULL,
            'Name=' || :NEW.full_name || ', Status=' || :NEW.status
        );
    ELSIF UPDATING AND NVL(:OLD.status, '~') <> NVL(:NEW.status, '~') THEN
        INSERT INTO audit_log (
            table_name, record_id, action_type, old_value, new_value
        ) VALUES (
            'MEMBERS',
            :NEW.member_id,
            'STATUS_CHANGE',
            'Status=' || :OLD.status,
            'Status=' || :NEW.status
        );
    END IF;
END;
/

-- -----------------------------------------------------------------------------
-- 3. Trigger on BOOK_ISSUES: logs ISSUE (INSERT) and RETURN (UPDATE)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_audit_book_issues
AFTER INSERT OR UPDATE OF status, return_date ON book_issues
FOR EACH ROW
BEGIN
    IF INSERTING THEN
        INSERT INTO audit_log (
            table_name, record_id, action_type, old_value, new_value
        ) VALUES (
            'BOOK_ISSUES',
            :NEW.issue_id,
            'ISSUE',
            NULL,
            'BookID=' || :NEW.book_id ||
            ', MemberID=' || :NEW.member_id ||
            ', DueDate=' || TO_CHAR(:NEW.due_date, 'YYYY-MM-DD')
        );
    ELSIF UPDATING AND :OLD.status = 'ISSUED' AND :NEW.status = 'RETURNED' THEN
        INSERT INTO audit_log (
            table_name, record_id, action_type, old_value, new_value
        ) VALUES (
            'BOOK_ISSUES',
            :NEW.issue_id,
            'RETURN',
            'Status=' || :OLD.status,
            'Status=' || :NEW.status ||
            ', ReturnDate=' || TO_CHAR(:NEW.return_date, 'YYYY-MM-DD')
        );
    END IF;
END;
/

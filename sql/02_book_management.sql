-- =============================================================================
-- File:        02_book_management.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      1 - Book Management
-- Description: Demonstrates SQL queries (INSERT, UPDATE, DELETE, SELECT, WHERE,
--              LIKE, aggregate functions) and reusable PL/SQL procedures for
--              adding, updating, deleting, and searching books.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

SET SERVEROUTPUT ON;

-- -----------------------------------------------------------------------------
-- 1. PL/SQL Procedures for Book Management
-- -----------------------------------------------------------------------------

-- 1.1 Add a new book (validates positive copies and duplicate ISBN)
CREATE OR REPLACE PROCEDURE add_book (
    p_isbn           IN  books.isbn%TYPE,
    p_title          IN  books.title%TYPE,
    p_author         IN  books.author%TYPE,
    p_category       IN  books.category%TYPE,
    p_publisher      IN  books.publisher%TYPE      DEFAULT NULL,
    p_published_year IN  books.published_year%TYPE DEFAULT NULL,
    p_total_copies   IN  books.total_copies%TYPE   DEFAULT 1,
    p_book_id        OUT books.book_id%TYPE
) IS
    v_count NUMBER;
BEGIN
    IF TRIM(p_isbn) IS NULL OR TRIM(p_title) IS NULL OR TRIM(p_author) IS NULL OR TRIM(p_category) IS NULL THEN
        RAISE_APPLICATION_ERROR(-20001, 'ISBN, title, author, and category are mandatory.');
    END IF;

    IF p_total_copies IS NULL OR p_total_copies < 1 THEN
        RAISE_APPLICATION_ERROR(-20002, 'Total copies must be at least 1 when adding a new book.');
    END IF;

    SELECT COUNT(*)
    INTO v_count
    FROM books
    WHERE UPPER(TRIM(isbn)) = UPPER(TRIM(p_isbn));

    IF v_count > 0 THEN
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
    DBMS_OUTPUT.PUT_LINE('Book added successfully. Book ID: ' || p_book_id || ' | Title: ' || p_title);
EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20003, 'Duplicate ISBN detected: ' || p_isbn);
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END add_book;
/

-- 1.2 Update book details (safely recalculates available_copies when total_copies changes)
CREATE OR REPLACE PROCEDURE update_book (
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
    v_new_avail     books.available_copies%TYPE;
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
            'Cannot reduce total_copies to ' || v_new_total ||
            ' because ' || v_issued_copies || ' copies are currently issued.'
        );
    END IF;

    v_new_avail := v_new_total - v_issued_copies;

    UPDATE books
    SET title          = NVL(TRIM(p_title), title),
        author         = NVL(TRIM(p_author), author),
        category       = NVL(TRIM(p_category), category),
        publisher      = NVL(TRIM(p_publisher), publisher),
        published_year = NVL(p_published_year, published_year),
        total_copies   = v_new_total,
        available_copies = v_new_avail,
        updated_at     = SYSDATE
    WHERE book_id = p_book_id;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE(
        'Book ID ' || p_book_id || ' updated. Total copies: ' || v_new_total ||
        ', Available copies: ' || v_new_avail
    );
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20005, 'Book ID ' || p_book_id || ' not found.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END update_book;
/

-- 1.3 Delete a book only when it has no issue or reservation history
CREATE OR REPLACE PROCEDURE delete_book (
    p_book_id IN books.book_id%TYPE
) IS
    v_title      books.title%TYPE;
    v_issue_cnt  NUMBER;
    v_res_cnt    NUMBER;
BEGIN
    SELECT title INTO v_title
    FROM books
    WHERE book_id = p_book_id;

    SELECT COUNT(*) INTO v_issue_cnt
    FROM book_issues
    WHERE book_id = p_book_id;

    SELECT COUNT(*) INTO v_res_cnt
    FROM reservations
    WHERE book_id = p_book_id;

    IF v_issue_cnt > 0 OR v_res_cnt > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20006,
            'Cannot delete "' || v_title || '" (Book ID ' || p_book_id ||
            ') because it has ' || v_issue_cnt || ' issue record(s) and ' ||
            v_res_cnt || ' reservation record(s).'
        );
    END IF;

    DELETE FROM books WHERE book_id = p_book_id;
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Deleted book "' || v_title || '" (Book ID ' || p_book_id || ').');
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20005, 'Book ID ' || p_book_id || ' not found.');
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END delete_book;
/

-- -----------------------------------------------------------------------------
-- 2. Standard SQL Queries (Search, Availability, Aggregates)
-- -----------------------------------------------------------------------------

-- 2.1 Search books by title (case-insensitive partial match using LIKE)
SELECT book_id, isbn, title, author, category, available_copies, total_copies
FROM books
WHERE UPPER(title) LIKE '%' || UPPER('Oracle') || '%'
ORDER BY title;

-- 2.2 Search books by author
SELECT book_id, isbn, title, author, category, available_copies, total_copies
FROM books
WHERE UPPER(author) LIKE '%' || UPPER('Martin') || '%'
ORDER BY title;

-- 2.3 Search books by category
SELECT book_id, isbn, title, author, category, available_copies, total_copies
FROM books
WHERE UPPER(category) LIKE '%' || UPPER('Database') || '%'
ORDER BY title;

-- 2.4 Display currently available books
SELECT book_id, title, author, category, available_copies, total_copies
FROM books
WHERE available_copies > 0
ORDER BY category, title;

-- 2.5 Inventory summary by category using aggregate functions
SELECT
    category,
    COUNT(*)                             AS total_titles,
    SUM(total_copies)                    AS total_copies,
    SUM(available_copies)                AS available_copies,
    SUM(total_copies - available_copies) AS currently_issued_copies,
    ROUND(AVG(total_copies), 2)          AS avg_copies_per_title
FROM books
GROUP BY category
ORDER BY total_titles DESC, category;

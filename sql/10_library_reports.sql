-- =============================================================================
-- File:        10_library_reports.sql
-- Project:     Library Management System (Oracle SQL & PL/SQL)
-- Module:      7 - Library Reports
-- Description: Analytical and operational SQL reports using JOIN, GROUP BY,
--              HAVING, ORDER BY, subqueries, and analytic functions.
-- Prerequisite: Run 01_tables_and_sample_data.sql first.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Most Borrowed Books (with RANK)
-- -----------------------------------------------------------------------------
SELECT
    b.book_id,
    b.title,
    b.author,
    b.category,
    COUNT(bi.issue_id) AS times_borrowed,
    RANK() OVER (ORDER BY COUNT(bi.issue_id) DESC) AS popularity_rank
FROM books b
LEFT JOIN book_issues bi ON bi.book_id = b.book_id
GROUP BY b.book_id, b.title, b.author, b.category
ORDER BY times_borrowed DESC, b.title;

-- -----------------------------------------------------------------------------
-- 2. Members Who Borrowed the Most Books (Members with >= 1 Borrow)
-- -----------------------------------------------------------------------------
SELECT
    m.member_id,
    m.full_name,
    m.status,
    COUNT(bi.issue_id) AS total_borrows,
    COUNT(CASE WHEN bi.status = 'ISSUED' THEN 1 END) AS currently_held,
    DENSE_RANK() OVER (ORDER BY COUNT(bi.issue_id) DESC) AS borrow_rank
FROM members m
JOIN book_issues bi ON bi.member_id = m.member_id
GROUP BY m.member_id, m.full_name, m.status
HAVING COUNT(bi.issue_id) >= 1
ORDER BY total_borrows DESC, m.full_name;

-- -----------------------------------------------------------------------------
-- 3. Currently Issued Books
-- -----------------------------------------------------------------------------
SELECT
    bi.issue_id,
    b.title      AS book_title,
    m.full_name  AS member_name,
    bi.issue_date,
    bi.due_date,
    CASE
        WHEN TRUNC(SYSDATE) > TRUNC(bi.due_date) THEN 'OVERDUE'
        ELSE 'ON TIME'
    END AS loan_health
FROM book_issues bi
JOIN books   b ON b.book_id   = bi.book_id
JOIN members m ON m.member_id = bi.member_id
WHERE bi.status = 'ISSUED'
ORDER BY bi.due_date ASC;

-- -----------------------------------------------------------------------------
-- 4. Overdue Books (with Overdue Days and Estimated Fine)
-- -----------------------------------------------------------------------------
SELECT
    bi.issue_id,
    b.title      AS book_title,
    m.full_name  AS member_name,
    m.phone,
    bi.issue_date,
    bi.due_date,
    TRUNC(SYSDATE) - TRUNC(bi.due_date) AS overdue_days,
    (TRUNC(SYSDATE) - TRUNC(bi.due_date)) * ls.fine_per_day AS estimated_fine
FROM book_issues bi
JOIN books            b  ON b.book_id    = bi.book_id
JOIN members          m  ON m.member_id  = bi.member_id
CROSS JOIN library_settings ls
WHERE bi.status = 'ISSUED'
  AND TRUNC(bi.due_date) < TRUNC(SYSDATE)
  AND ls.setting_id = 1
ORDER BY overdue_days DESC;

-- -----------------------------------------------------------------------------
-- 5. Available Books by Category (Only Categories With Available Stock)
-- -----------------------------------------------------------------------------
SELECT
    category,
    COUNT(*)              AS titles_in_category,
    SUM(total_copies)     AS total_copies,
    SUM(available_copies) AS available_copies
FROM books
GROUP BY category
HAVING SUM(available_copies) > 0
ORDER BY available_copies DESC, category;

-- -----------------------------------------------------------------------------
-- 6. Monthly Issue and Return Statistics
-- -----------------------------------------------------------------------------
SELECT
    month_label,
    SUM(issues_count)  AS books_issued,
    SUM(returns_count) AS books_returned
FROM (
    SELECT TO_CHAR(issue_date, 'YYYY-MM') AS month_label, 1 AS issues_count, 0 AS returns_count
    FROM book_issues
    UNION ALL
    SELECT TO_CHAR(return_date, 'YYYY-MM') AS month_label, 0 AS issues_count, 1 AS returns_count
    FROM book_issues
    WHERE return_date IS NOT NULL
)
GROUP BY month_label
ORDER BY month_label DESC;

-- -----------------------------------------------------------------------------
-- 7. Total Fine Collected vs. Unpaid / Waived Summary
-- -----------------------------------------------------------------------------
SELECT
    NVL(SUM(CASE WHEN paid_status = 'PAID'   THEN fine_amount ELSE 0 END), 0) AS total_fine_collected,
    NVL(SUM(CASE WHEN paid_status = 'UNPAID' THEN fine_amount ELSE 0 END), 0) AS total_fine_outstanding,
    NVL(SUM(CASE WHEN paid_status = 'WAIVED' THEN fine_amount ELSE 0 END), 0) AS total_fine_waived,
    NVL(SUM(fine_amount), 0)                                                  AS total_fines_assessed
FROM fines;

-- -----------------------------------------------------------------------------
-- 8. Members With Outstanding (Unpaid) Fines
-- -----------------------------------------------------------------------------
SELECT
    m.member_id,
    m.full_name,
    m.email,
    m.phone,
    COUNT(f.fine_id)   AS unpaid_fine_count,
    SUM(f.fine_amount) AS total_outstanding_fine
FROM members m
JOIN fines f ON f.member_id = m.member_id
WHERE f.paid_status = 'UNPAID'
GROUP BY m.member_id, m.full_name, m.email, m.phone
HAVING SUM(f.fine_amount) > 0
ORDER BY total_outstanding_fine DESC;

-- -----------------------------------------------------------------------------
-- 9. Subquery Report: Books Borrowed More Often Than Average
-- -----------------------------------------------------------------------------
SELECT
    b.book_id,
    b.title,
    COUNT(bi.issue_id) AS borrow_count
FROM books b
JOIN book_issues bi ON bi.book_id = b.book_id
GROUP BY b.book_id, b.title
HAVING COUNT(bi.issue_id) > (
    SELECT AVG(cnt)
    FROM (
        SELECT COUNT(*) AS cnt
        FROM book_issues
        GROUP BY book_id
    )
)
ORDER BY borrow_count DESC;

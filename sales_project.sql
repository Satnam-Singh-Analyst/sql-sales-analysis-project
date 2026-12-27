/* =========================================
   SALES ANALYSIS PROJECT (SQL)
   Author: Satnam Singh
   Purpose: SQL practice project (beginner to intermediate)

   Requires MySQL 8.0+ (CTEs and window functions such as
   LAG / RANK / DENSE_RANK do not exist in MySQL 5.7).

   Data: SYNTHETIC, hand-seeded demo data -- 10 customers,
   10 products, 15 orders and 15 order items, Jan-Jun 2026.
   It is not real business data, so every "insight" below is
   arithmetic on invented numbers; the point is the query
   techniques. Known simplifications of the seed data:
     - every order has exactly ONE line item, quantity always 1
       (the many-to-many design is never actually exercised);
     - orders.amount always equals that single item's price;
     - June 2026 contains one order on 1 June (partial month).

   Built with AI assistance (Gemini), then audited line by line
   and corrected: month bucketing, missing-month handling,
   division guard, deterministic ordering, window frame,
   zero-order customers, and a unit_price snapshot (below).
========================================= */


/* =========================
   1. CREATE DATABASE

   WARNING -- DESTRUCTIVE: the DROP DATABASE below deletes the
   ENTIRE sales_project database if it already exists, so the
   script can be re-run from scratch. That is only acceptable
   for this disposable practice database. Never run this script
   against a server holding data you care about without first
   removing/renaming that statement and checking which database
   you are connected to (e.g. SELECT DATABASE(); SHOW DATABASES;).
========================= */

DROP DATABASE IF EXISTS sales_project;
CREATE DATABASE sales_project;
USE sales_project;


/* =========================
   2. CREATE TABLES
   Grain: one row per customer / product / order / order line.
   order_items is the junction table resolving the many-to-many
   relationship between orders and products.
========================= */

CREATE TABLE customers (
    customer_id INT PRIMARY KEY,
    customer_name VARCHAR(100) NOT NULL,
    city VARCHAR(50)              -- free text; no city lookup table
);

CREATE TABLE products (
    product_id INT PRIMARY KEY,
    product_name VARCHAR(100) NOT NULL,
    category VARCHAR(50) NOT NULL, -- free text; no category lookup table
    price DECIMAL(10,2) NOT NULL CHECK (price >= 0)
    -- DECIMAL, not FLOAT: exact decimal arithmetic for money.
    -- This is the CURRENT catalogue price only (no price history).
);

CREATE TABLE orders (
    order_id INT PRIMARY KEY,
    customer_id INT NOT NULL,
    order_date DATE NOT NULL,
    amount DECIMAL(10,2) NOT NULL CHECK (amount >= 0),
    FOREIGN KEY (customer_id) REFERENCES customers(customer_id)
    -- No status (cancelled/returned), discount, tax or shipping.
    -- amount duplicates the sum of the order's lines in this seed;
    -- the reconciliation check at the end verifies they agree.
);

CREATE TABLE order_items (
    order_item_id INT PRIMARY KEY,
    order_id INT NOT NULL,
    product_id INT NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    unit_price DECIMAL(10,2) NOT NULL CHECK (unit_price >= 0),
    FOREIGN KEY (order_id) REFERENCES orders(order_id),
    FOREIGN KEY (product_id) REFERENCES products(product_id)
    -- unit_price is a SNAPSHOT of the price actually charged,
    -- copied from products.price at sale time. Without it, line
    -- revenue would have to be computed from today's catalogue
    -- price, so changing a product price would silently rewrite
    -- historical revenue. Revenue queries below therefore use
    -- quantity * unit_price, never products.price.
);


/* =========================
   3. INSERT DATA (synthetic, hand-seeded)
========================= */

INSERT INTO customers VALUES
(1,'Aman Sharma','Delhi'),
(2,'Rahul Verma','Mumbai'),
(3,'Simran Kaur','Chandigarh'),
(4,'Neha Singh','Pune'),
(5,'Vikram Malhotra','Bangalore'),
(6,'Priya Mehta','Hyderabad'),
(7,'Arjun Patel','Ahmedabad'),
(8,'Sneha Kapoor','Jaipur'),
(9,'Rohan Gupta','Kolkata'),
(10,'Karan Joshi','Lucknow');

INSERT INTO products VALUES
(101,'iPhone 15','Electronics',79999),
(102,'Samsung Galaxy S24','Electronics',74999),
(103,'Dell Laptop','Computers',65000),
(104,'HP Laptop','Computers',62000),
(105,'Boat Headphones','Accessories',2999),
(106,'Apple Watch','Wearables',45999),
(107,'Nike Shoes','Fashion',5999),
(108,'Adidas T-Shirt','Fashion',1999),
(109,'Office Chair','Furniture',8999),
(110,'Study Table','Furniture',11999);

INSERT INTO orders VALUES
(1001,1,'2026-01-10',79999),
(1002,2,'2026-01-15',65000),
(1003,3,'2026-02-05',2999),
(1004,4,'2026-02-20',45999),
(1005,5,'2026-03-01',5999),
(1006,1,'2026-03-12',11999),
(1007,6,'2026-03-18',74999),
(1008,7,'2026-04-02',62000),
(1009,8,'2026-04-10',1999),
(1010,9,'2026-04-15',8999),
(1011,10,'2026-05-01',79999),
(1012,2,'2026-05-05',45999),
(1013,3,'2026-05-11',5999),
(1014,4,'2026-05-20',65000),
(1015,5,'2026-06-01',2999);

-- unit_price snapshots the product price charged on each line.
INSERT INTO order_items VALUES
(1,1001,101,1,79999),
(2,1002,103,1,65000),
(3,1003,105,1,2999),
(4,1004,106,1,45999),
(5,1005,107,1,5999),
(6,1006,110,1,11999),
(7,1007,102,1,74999),
(8,1008,104,1,62000),
(9,1009,108,1,1999),
(10,1010,109,1,8999),
(11,1011,101,1,79999),
(12,1012,106,1,45999),
(13,1013,107,1,5999),
(14,1014,103,1,65000),
(15,1015,105,1,2999);


/* =========================
   4. ANALYTICS QUERIES
   Every ORDER BY ends with a unique tiebreaker so results are
   deterministic even when the headline measure ties.
========================= */


/* 1. Total spending per customer
   INNER JOIN: customers with zero orders are excluded here
   (none exist in this seed). Query 6 uses LEFT JOIN to keep them.
   Group by the primary key as well as the name: grouping by name
   alone would merge two different customers who share a name.
   Expected: Rahul Verma and Neha Singh tied first at 110999. */
SELECT c.customer_id,
       c.customer_name,
       SUM(o.amount) AS total_spending
FROM customers c
JOIN orders o
  ON c.customer_id = o.customer_id
GROUP BY c.customer_id, c.customer_name
ORDER BY total_spending DESC, c.customer_id;


/* 2. Top 3 highest spending customers
   LIMIT cuts at the boundary, so among tied totals the
   customer_id tiebreaker decides who is included -- deterministic,
   but still an arbitrary choice between equals. Use RANK()
   (query 8) instead if all tied customers must be kept.
   Expected: Rahul Verma 110999, Neha Singh 110999, Aman Sharma 91998. */
SELECT c.customer_id,
       c.customer_name,
       SUM(o.amount) AS total_spending
FROM customers c
JOIN orders o
  ON c.customer_id = o.customer_id
GROUP BY c.customer_id, c.customer_name
ORDER BY total_spending DESC, c.customer_id
LIMIT 3;


/* 3. Monthly revenue analysis
   Bucket by year-month, NOT MONTH(order_date): MONTH() returns
   1-12, so January 2026 and January 2027 would merge into one row.
   The recursive calendar spine lists every month from the first
   to the last order, so a month with no sales still appears
   (revenue 0) instead of silently disappearing.
   Expected: 2026-01 144999, 02 48998, 03 92997, 04 72998,
             05 196997, 06 2999 (June is a partial month). */
WITH RECURSIVE bounds AS (
    SELECT CAST(DATE_FORMAT(MIN(order_date), '%Y-%m-01') AS DATE) AS first_month,
           CAST(DATE_FORMAT(MAX(order_date), '%Y-%m-01') AS DATE) AS last_month
    FROM orders
),
calendar AS (
    SELECT first_month AS month_start FROM bounds
    UNION ALL
    SELECT cal.month_start + INTERVAL 1 MONTH
    FROM calendar cal
    JOIN bounds b ON cal.month_start < b.last_month
)
SELECT DATE_FORMAT(cal.month_start, '%Y-%m') AS month_year,
       COALESCE(SUM(o.amount), 0) AS revenue
FROM calendar cal
LEFT JOIN orders o
  ON o.order_date >= cal.month_start
 AND o.order_date <  cal.month_start + INTERVAL 1 MONTH
GROUP BY cal.month_start
ORDER BY cal.month_start;


/* 4. Product performance (units and revenue per product)
   Units alone do not rank products by value: five products tie
   at 2 units, but iPhone 15 earned 159998 while Boat Headphones
   earned 5998. Revenue uses the unit_price snapshot. */
SELECT p.product_id,
       p.product_name,
       SUM(oi.quantity) AS total_sold,
       SUM(oi.quantity * oi.unit_price) AS revenue
FROM products p
JOIN order_items oi
  ON p.product_id = oi.product_id
GROUP BY p.product_id, p.product_name
ORDER BY total_sold DESC, revenue DESC, p.product_id;


/* 5. Category-wise revenue analysis
   Computed at line grain from the unit_price snapshot, so later
   catalogue price changes cannot rewrite historical revenue.
   (Summing orders.amount after joining order_items would
   double-count multi-item orders -- the fan-out trap; amount is
   only ever summed at order grain in this script.)
   Expected: Electronics 234997 (42.0% of 559988 total),
             Computers 192000, Wearables 91998, Furniture 20998,
             Fashion 13997, Accessories 5998. */
SELECT p.category,
       SUM(oi.quantity * oi.unit_price) AS revenue
FROM products p
JOIN order_items oi
  ON p.product_id = oi.product_id
GROUP BY p.category
ORDER BY revenue DESC, p.category;


-- =========================
-- 5. ADVANCED ANALYTICS QUERIES
-- =========================


/* 6. Repeat vs one-time customers
   LEFT JOIN keeps zero-order customers, and COUNT(o.order_id)
   counts only non-NULL order ids, so they correctly get 0
   (COUNT(*) would wrongly give them 1). The CASE therefore
   needs a third branch: a customer who never bought is not a
   "one-time" customer. No zero-order customer exists in this
   seed, but the query is correct if one is added.
   Expected: 5 repeat (2 orders each), 5 one-time, 0 no-orders. */
SELECT c.customer_id,
       c.customer_name,
       COUNT(o.order_id) AS total_orders,
       CASE
           WHEN COUNT(o.order_id) > 1 THEN 'Repeat Customer'
           WHEN COUNT(o.order_id) = 1 THEN 'One-Time Customer'
           ELSE 'No Orders'
       END AS customer_type
FROM customers c
LEFT JOIN orders o
  ON c.customer_id = o.customer_id
GROUP BY c.customer_id, c.customer_name
ORDER BY total_orders DESC, c.customer_id;


/* 7. Monthly revenue growth analysis (CTE + LAG)
   Same year-month bucketing and calendar spine as query 3, so
   LAG() always compares against the previous CALENDAR month --
   without the spine, a missing month would make LAG silently
   compare across a two-month gap and still call it
   month-over-month. NULLIF(prev, 0) guards the division: growth
   after a zero-revenue month is NULL (undefined), not an error
   or a fake number. The first month has no predecessor, so its
   growth is NULL too -- correctly, not 0.
   Expected growth %: Feb -66.21, Mar +89.80, Apr -21.50,
   May +169.87, Jun -98.48. The June figure is a partial-month
   artefact (one order on 1 June), not a business collapse;
   always flag incomplete periods before quoting growth. */
WITH RECURSIVE bounds AS (
    SELECT CAST(DATE_FORMAT(MIN(order_date), '%Y-%m-01') AS DATE) AS first_month,
           CAST(DATE_FORMAT(MAX(order_date), '%Y-%m-01') AS DATE) AS last_month
    FROM orders
),
calendar AS (
    SELECT first_month AS month_start FROM bounds
    UNION ALL
    SELECT cal.month_start + INTERVAL 1 MONTH
    FROM calendar cal
    JOIN bounds b ON cal.month_start < b.last_month
),
monthly_sales AS (
    SELECT cal.month_start,
           DATE_FORMAT(cal.month_start, '%Y-%m') AS month_year,
           COALESCE(SUM(o.amount), 0) AS revenue
    FROM calendar cal
    LEFT JOIN orders o
      ON o.order_date >= cal.month_start
     AND o.order_date <  cal.month_start + INTERVAL 1 MONTH
    GROUP BY cal.month_start
),
with_previous AS (
    SELECT month_year,
           revenue,
           LAG(revenue) OVER (ORDER BY month_start) AS prev_month_revenue
    FROM monthly_sales
)
SELECT month_year,
       revenue,
       prev_month_revenue,
       ROUND((revenue - prev_month_revenue)
             / NULLIF(prev_month_revenue, 0) * 100, 2) AS growth_percent
FROM with_previous
ORDER BY month_year;


/* 8. Best product in each category (RANK)
   Window functions run AFTER GROUP BY aggregation; PARTITION BY
   restarts the ranking inside each category. Grouping includes
   product_id so two distinct products sharing a name never merge.
   RANK gives tied products the same rank, so this returns 7 rows
   for 6 categories: Furniture ties (Office Chair 1 unit,
   Study Table 1 unit, both rank 1). Keeping ties is a business
   choice -- ROW_NUMBER with a revenue/name tiebreaker would
   force a single winner instead. */
WITH ranked_products AS (
    SELECT p.category,
           p.product_id,
           p.product_name,
           SUM(oi.quantity) AS total_sold,
           RANK() OVER (PARTITION BY p.category
                        ORDER BY SUM(oi.quantity) DESC) AS rnk
    FROM products p
    JOIN order_items oi
      ON p.product_id = oi.product_id
    GROUP BY p.category, p.product_id, p.product_name
)
SELECT category, product_id, product_name, total_sold
FROM ranked_products
WHERE rnk = 1
ORDER BY category, product_name, product_id;


/* 9. Running total of revenue over time
   The frame is explicit: ROWS BETWEEN UNBOUNDED PRECEDING AND
   CURRENT ROW accumulates one order at a time, with order_id
   breaking same-date ties. The default frame with ORDER BY is
   RANGE, which would give same-date ("peer") orders the same
   cumulative total including all peers -- a different answer.
   Expected final running total: 559988. */
SELECT order_id,
       order_date,
       amount,
       SUM(amount) OVER (
           ORDER BY order_date, order_id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS running_total
FROM orders
ORDER BY order_date, order_id;


/* 10. Customer ranking by spending (DENSE_RANK)
   Tied customers share a rank with no gaps after them
   (1, 1, 2, ...), unlike RANK (1, 1, 3, ...).
   Expected: Rahul Verma and Neha Singh rank 1 (110999),
   Aman Sharma 2, Karan Joshi 3, Priya Mehta 4, Arjun Patel 5,
   Rohan Gupta 6, Vikram Malhotra and Simran Kaur 7,
   Sneha Kapoor 8. INNER JOIN excludes zero-spend customers. */
WITH customer_spending AS (
    SELECT c.customer_id,
           c.customer_name,
           SUM(o.amount) AS total_spent
    FROM customers c
    JOIN orders o
      ON c.customer_id = o.customer_id
    GROUP BY c.customer_id, c.customer_name
)
SELECT customer_id,
       customer_name,
       total_spent,
       DENSE_RANK() OVER (ORDER BY total_spent DESC) AS rnk
FROM customer_spending
ORDER BY total_spent DESC, customer_id;


/* 11. Customer value segmentation (CASE)
   LEFT JOIN + COALESCE keeps zero-order customers at 0 spend
   instead of dropping them. The thresholds are illustrative
   round numbers chosen to split this tiny synthetic sample
   (2 VIP / 4 Regular / 4 Low-value); on real data they should
   be derived from the spend distribution or margin, not picked
   as round numbers, and a proper segmentation would add recency
   and frequency (RFM), not spend alone. */
WITH customer_spending AS (
    SELECT c.customer_id,
           c.customer_name,
           COALESCE(SUM(o.amount), 0) AS total_spent
    FROM customers c
    LEFT JOIN orders o
      ON c.customer_id = o.customer_id
    GROUP BY c.customer_id, c.customer_name
)
SELECT customer_id,
       customer_name,
       total_spent,
       CASE
           WHEN total_spent = 0 THEN 'No Orders'
           WHEN total_spent >= 100000 THEN 'VIP Customer'
           WHEN total_spent >= 50000 THEN 'Regular Customer'
           ELSE 'Low-value Customer'
       END AS segment
FROM customer_spending
ORDER BY total_spent DESC, customer_id;


/* 12. Reconciliation check: order amount vs sum of its lines
   Returns one row per order where orders.amount disagrees with
   SUM(quantity * unit_price) over its lines. Expected on this
   seed: ZERO rows (the two revenue definitions agree, total
   559988 both ways). In real data they diverge through
   discounts, tax, shipping and returns, and one source of
   truth -- normally the line items -- must be chosen. */
SELECT o.order_id,
       o.amount AS order_amount,
       COALESCE(SUM(oi.quantity * oi.unit_price), 0) AS lines_total
FROM orders o
LEFT JOIN order_items oi
  ON oi.order_id = o.order_id
GROUP BY o.order_id, o.amount
HAVING o.amount <> COALESCE(SUM(oi.quantity * oi.unit_price), 0)
ORDER BY o.order_id;

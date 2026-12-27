# Sales Analysis SQL Project

## Author
Satnam Singh — incoming MA Economics candidate, Massey University (Auckland/Albany), starting February 2027.

Built with AI assistance (Gemini), then audited line by line and corrected. The corrections are described under [Audit fixes](#audit-fixes-applied) below; I can explain and defend every query in the script.

---

## What this is

A **SQL practice project** (beginner to intermediate) in a single MySQL script, [`sales_project.sql`](sales_project.sql). It creates a small sales database — `customers`, `products`, `orders`, `order_items` — seeds it with demo data, then runs 12 queries progressing from `GROUP BY` aggregation to CTEs and window functions (`LAG`, `RANK`, `DENSE_RANK`, running total).

**The data is synthetic and hand-seeded**: 10 customers, 10 products, **15 orders** and 15 order items, January–June 2026, Indian cities, prices in ₹. It is not real business data, so the numbers below are arithmetic on invented data — the point of the project is the query techniques (grain, joins, aggregation, window frames), not the "insights".

**Requires MySQL 8.0+** — CTEs and window functions do not exist in MySQL 5.7.

> ⚠️ **Destructive first step:** the script starts with `DROP DATABASE IF EXISTS sales_project;` so it can be re-run from scratch. That deletes the entire database of that name if one exists. Only run it against a disposable practice server, or remove/rename that statement first.

---

## Database structure

| Table | Grain | Notes |
|---|---|---|
| `customers` | one row per customer | `city` is free text (no lookup table) and is not used by any query |
| `products` | one row per product | `category` is free text; `price` is the *current* catalogue price, `DECIMAL(10,2)` for exact money arithmetic |
| `orders` | one row per order | FK to `customers`; no status/discount/tax/shipping |
| `order_items` | one row per order line | Junction table for the many-to-many orders↔products relationship; carries a `unit_price` **snapshot** of the price actually charged |

Relationships: one customer → many orders; one order → many order lines; one product → many order lines.

The `unit_price` snapshot matters: line revenue is `quantity * unit_price`, so changing `products.price` later cannot silently rewrite historical revenue.

---

## Queries

**Basic**
1. Total spending per customer
2. Top 3 customers by spending
3. Monthly revenue (year-month buckets, calendar spine so empty months show as 0)
4. Product performance (units *and* revenue)
5. Category-wise revenue (from the `unit_price` snapshot)

**Advanced**
6. Repeat vs one-time vs no-orders customers (`LEFT JOIN` + `CASE`)
7. Month-over-month revenue growth (recursive calendar spine + `LAG`, `NULLIF` division guard)
8. Top product per category (`RANK` partitioned by category)
9. Running total of revenue (explicit `ROWS` window frame)
10. Customer ranking by spending (`DENSE_RANK`)
11. Customer value segmentation — VIP / Regular / Low-value / No Orders (`CASE` on total spend)
12. Reconciliation check: `orders.amount` vs the sum of its lines (expected: zero mismatches)

Every `ORDER BY` ends with a unique tiebreaker, so results are deterministic even when the headline measure ties.

---

## Verified results on the seed data

These were recomputed independently from the seed inserts:

- **Total revenue ₹559,988** (15 orders; order amounts and line totals agree).
- **Top category: Electronics ₹234,997 — 42.0% of total**, then Computers ₹192,000, Wearables ₹91,998, Furniture ₹20,998, Fashion ₹13,997, Accessories ₹5,998.
- **Top customers tied: Rahul Verma and Neha Singh, ₹110,999 each**, then Aman Sharma ₹91,998.
- **5 of 10 customers are repeat customers** (2 orders each); the other 5 ordered once.
- Monthly revenue: Jan ₹144,999 · Feb ₹48,998 · Mar ₹92,997 · Apr ₹72,998 · May ₹196,997 · Jun ₹2,999.
- Month-over-month growth: Feb −66.21% · Mar +89.80% · Apr −21.50% · May +169.87% · **Jun −98.48% — a partial-month artefact** (June contains a single ₹2,999 order on 1 June), not a business collapse. Incomplete periods must be flagged before quoting growth.
- Top-product-per-category returns **7 rows for 6 categories**: Furniture ties (Office Chair and Study Table, 1 unit each, both `RANK` 1). Keeping ties vs forcing one winner with `ROW_NUMBER` is a business choice.
- Five products tie at 2 units sold, but revenue separates them (iPhone 15 ₹159,998 vs Boat Headphones ₹5,998) — units alone do not rank products by value.
- Segmentation (illustrative thresholds): 2 VIP (≥ ₹100,000), 4 Regular (≥ ₹50,000), 4 Low-value. On real data thresholds should come from the spend distribution or margin, and segmentation should add recency/frequency (RFM), not spend alone.

---

## Limitations (stated plainly)

- **Every order has exactly one line item, quantity always 1**, and `orders.amount` always equals that item's price — so the many-to-many design, multi-item baskets, quantities > 1, discounts and returns are never exercised. A stronger seed would add those, plus a zero-order customer, a cancelled order, and orders spanning a year boundary.
- `city` and `category` are unnormalised free text; typos would create fake groups.
- No order status, channel, discount, tax or shipping; `orders.amount` duplicates the line sum (query 12 checks they agree — in real data one source of truth, normally the lines, must be chosen).
- Repeat = "more than one order in six months" is a crude loyalty proxy; no recency or RFM.
- 15 invented orders: every percentage above is small-sample volatile.

---

## Audit fixes applied

An earlier version of this README promised VIP/Regular/Low-value segmentation that was not in the script, and claimed other techniques that were never used. Rather than only deleting claims, the segmentation query was actually implemented (query 11); the unsupported technique claims were removed. The audit also fixed:

- **Month bucketing:** `MONTH(order_date)` merged the same month across years → `DATE_FORMAT(order_date, '%Y-%m')`.
- **Missing months:** a recursive calendar spine zero-fills empty months, so `LAG` compares against the previous *calendar* month instead of silently spanning a gap.
- **Division guard:** `NULLIF(prev_month_revenue, 0)` — growth after a zero month is `NULL`, not an error.
- **Deterministic ordering:** unique tiebreakers on every `ORDER BY` (including the `LIMIT 3` boundary).
- **Running total:** explicit `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW` frame with an `order_id` tiebreaker (the default `RANGE` frame gives same-date orders identical peer totals).
- **Ranked products** group by `product_id`, not just name/category.
- **Zero-order customers:** third `CASE` branch (`No Orders`) instead of mislabelling them one-time; `COUNT(order_id)` vs `COUNT(*)` handled correctly.
- **`unit_price` snapshot** added to `order_items` and used by all line-revenue queries, so price changes no longer rewrite history (totals unchanged: still ₹559,988).
- `NOT NULL` / `CHECK` constraints, and the destructive `DROP DATABASE` is now loudly warned about.

---

## How to run

1. Install **MySQL 8.0+** (e.g. via MySQL Workbench).
2. Open `sales_project.sql` and run the whole script. It recreates the `sales_project` database from scratch (see the destructive-step warning above), seeds the demo data, and runs all 12 queries in order.
3. Compare your output with the verified results above.

## Concepts demonstrated

Grain and primary/foreign keys · `INNER` vs `LEFT JOIN` (and the fan-out trap when summing order amounts after joining lines) · `GROUP BY` with `SUM`/`COUNT` · `HAVING` vs `WHERE` · CTEs (including a recursive calendar spine) · window functions: `PARTITION BY`, `LAG`, `RANK` vs `DENSE_RANK` vs `ROW_NUMBER`, `ROWS` vs `RANGE` frames · `CASE` segmentation · `NULL` handling in counts and division · `DECIMAL` for money · deterministic ordering under ties.

## Project type

SQL portfolio / practice project — beginner to intermediate. It is foundational practice; it does not claim to be production or "advanced" analytics.

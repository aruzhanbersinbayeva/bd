--LABORATORY WORK 10 — TRANSACTIONS AND ISOLATION LEVELS (PostgreSQL)
/* 3.1 SETUP */
DROP TABLE IF EXISTS sells, bank_account, products, accounts CASCADE;

CREATE TABLE accounts (
                          id SERIAL PRIMARY KEY,
                          name VARCHAR(100) NOT NULL,
                          balance NUMERIC(10,2) NOT NULL DEFAULT 0
);
CREATE TABLE products (
                          id SERIAL PRIMARY KEY,
                          shop VARCHAR(100) NOT NULL,
                          product VARCHAR(100) NOT NULL,
                          price NUMERIC(10,2) NOT NULL
);
INSERT INTO accounts(name,balance) VALUES
                                       ('Alice',1000),('Bob',500),('Wally',750);
INSERT INTO products(shop,product,price) VALUES
                                             ('Joe''s Shop','Coke',2.50),('Joe''s Shop','Pepsi',3.00);
SELECT * FROM accounts;
SELECT * FROM products;

/* 3.2 TASK 1 — COMMIT */
BEGIN;
UPDATE accounts SET balance=balance-100 WHERE name='Alice';
UPDATE accounts SET balance=balance+100 WHERE name='Bob';
COMMIT;
SELECT * FROM accounts;
/*
a) Alice=900; Bob=600.
b) Both updates must succeed together.
c) Without a transaction, money could be deducted but not credited.
*/

/* 3.3 TASK 2 — ROLLBACK */
BEGIN;
UPDATE accounts SET balance=balance-500 WHERE name='Alice';
SELECT * FROM accounts WHERE name='Alice'; -- temporary: 400
ROLLBACK;
SELECT * FROM accounts WHERE name='Alice'; -- final: 900
/*
a) 400. b) 900. c) Use ROLLBACK to cancel incorrect/unwanted changes.
*/

/* 3.4 TASK 3 — SAVEPOINT */
BEGIN;
UPDATE accounts SET balance=balance-100 WHERE name='Alice';
SAVEPOINT my_savepoint;
UPDATE accounts SET balance=balance+100 WHERE name='Bob';
ROLLBACK TO my_savepoint;
UPDATE accounts SET balance=balance+100 WHERE name='Wally';
COMMIT;
SELECT * FROM accounts;
/*
a) Alice=800; Bob=600; Wally=850.
b) Bob's temporary credit was undone by ROLLBACK TO.
c) SAVEPOINT undoes part of a transaction, not all of it.
*/

/* 3.5 TASK 4 — READ COMMITTED AND SERIALIZABLE
   TWO SEPARATE SESSIONS REQUIRED.

SCENARIO A — READ COMMITTED
Reset once before starting:
DELETE FROM products;
INSERT INTO products(shop,product,price) VALUES
('Joe''s Shop','Coke',2.50),('Joe''s Shop','Pepsi',3.00);

SESSION 1:
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT * FROM products WHERE shop='Joe''s Shop';
-- Pause here.

SESSION 2:
BEGIN;
DELETE FROM products WHERE shop='Joe''s Shop';
INSERT INTO products(shop,product,price)
VALUES ('Joe''s Shop','Fanta',3.50);
COMMIT;

SESSION 1:
SELECT * FROM products WHERE shop='Joe''s Shop';
COMMIT;

Expected: first SELECT = Coke and Pepsi; second SELECT = Fanta.

SCENARIO B — SERIALIZABLE
Reset again before starting:
DELETE FROM products;
INSERT INTO products(shop,product,price) VALUES
('Joe''s Shop','Coke',2.50),('Joe''s Shop','Pepsi',3.00);

SESSION 1:
BEGIN ISOLATION LEVEL SERIALIZABLE;
SELECT * FROM products WHERE shop='Joe''s Shop';
-- Pause here.

SESSION 2:
BEGIN;
DELETE FROM products WHERE shop='Joe''s Shop';
INSERT INTO products(shop,product,price)
VALUES ('Joe''s Shop','Fanta',3.50);
COMMIT;

SESSION 1:
SELECT * FROM products WHERE shop='Joe''s Shop';
COMMIT;

Expected: Session 1 sees Coke and Pepsi both times (same snapshot).
Answers: a) READ COMMITTED sees Fanta in the second query.
b) SERIALIZABLE keeps the original snapshot.
c) READ COMMITTED takes a new snapshot per statement; SERIALIZABLE
uses stronger isolation and can abort conflicting transactions.
*/

/* 3.6 TASK 5 — REPEATABLE READ
   TWO SEPARATE SESSIONS REQUIRED.
Use the Coke and Pepsi rows from Scenario B.

SESSION 1:
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price),MIN(price) FROM products
WHERE shop='Joe''s Shop';
-- Expected: 3.00, 2.50. Pause.

SESSION 2:
BEGIN;
INSERT INTO products(shop,product,price)
VALUES ('Joe''s Shop','Sprite',4.00);
COMMIT;

SESSION 1:
SELECT MAX(price),MIN(price) FROM products
WHERE shop='Joe''s Shop';
-- Expected again: 3.00, 2.50.
COMMIT;

Answers: a) No, Session 1 does not see Sprite.
b) Phantom read: repeating a query returns extra/missing matching rows.
c) PostgreSQL REPEATABLE READ and SERIALIZABLE prevent phantom reads.
*/

/* 3.7 TASK 6 — DIRTY READ
   TWO SEPARATE SESSIONS REQUIRED.
First ensure Fanta exists at 3.50. If it already exists, do not insert.

INSERT INTO products(shop,product,price)
VALUES ('Joe''s Shop','Fanta',3.50);

SESSION 1:
BEGIN ISOLATION LEVEL READ UNCOMMITTED;
SELECT * FROM products WHERE shop='Joe''s Shop';
-- Pause.

SESSION 2:
BEGIN;
UPDATE products SET price=99.99 WHERE product='Fanta';
-- Do not commit.

SESSION 1:
SELECT * FROM products WHERE shop='Joe''s Shop';
-- It still sees the committed price, not 99.99.

SESSION 2:
ROLLBACK;

SESSION 1:
SELECT * FROM products WHERE shop='Joe''s Shop';
COMMIT;

Answers: a) No. PostgreSQL does not show uncommitted changes.
b) Dirty read = reading another transaction's uncommitted data.
c) It may show data later rolled back. PostgreSQL treats READ
UNCOMMITTED as READ COMMITTED.
*/

/* 4. INDEPENDENT EXERCISE 1 — TRANSFER $200
   Only transfer if Bob has enough money. */

BEGIN;
DO $$
    DECLARE v_balance NUMERIC(10,2);
    BEGIN
        SELECT balance INTO v_balance
        FROM accounts WHERE name='Bob' FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Bob account not found'; END IF;
        IF v_balance < 200 THEN RAISE EXCEPTION 'Insufficient funds'; END IF;
        UPDATE accounts SET balance=balance-200 WHERE name='Bob';
        UPDATE accounts SET balance=balance+200 WHERE name='Wally';
    END $$;
COMMIT;
SELECT * FROM accounts;
/* After Tasks 1–3: Bob=400; Wally=1050.
   If an exception occurs, the transaction is aborted; issue ROLLBACK. */

/* 4. INDEPENDENT EXERCISE 2 — MULTIPLE SAVEPOINTS */
BEGIN;
INSERT INTO products(shop,product,price) VALUES ('Joe''s Shop','Water',1.50);
SAVEPOINT sp1;
UPDATE products SET price=2.00
WHERE shop='Joe''s Shop' AND product='Water';
SAVEPOINT sp2;
DELETE FROM products WHERE shop='Joe''s Shop' AND product='Water';
ROLLBACK TO sp1;
COMMIT;
SELECT * FROM products WHERE product='Water';
/* Final result: Water remains at 1.50. Insert was before sp1;
   update and delete were after sp1 and are undone. */

/* 4. INDEPENDENT EXERCISE 3 — TWO $80 WITHDRAWALS
   TWO SEPARATE SESSIONS REQUIRED.

Create once:
CREATE TABLE bank_account (
 id SERIAL PRIMARY KEY, balance NUMERIC(10,2) NOT NULL
);
INSERT INTO bank_account(balance) VALUES (100);

READ COMMITTED demonstration:
SESSION 1:
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT balance FROM bank_account WHERE id=1; -- 100

SESSION 2:
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT balance FROM bank_account WHERE id=1; -- 100

SESSION 1:
UPDATE bank_account SET balance=balance-80 WHERE id=1;
COMMIT;

SESSION 2:
UPDATE bank_account SET balance=balance-80 WHERE id=1;
COMMIT;

The balance can become -60: both users checked 100 before updating.

Safer solution: reset balance to 100, then run this in each session,
one after another:
UPDATE bank_account
SET balance=balance-80
WHERE id=1 AND balance>=80
RETURNING balance;

First update returns 20; second returns no row.

SERIALIZABLE demonstration: reset balance to 100.
Both sessions begin SERIALIZABLE and SELECT the balance.
Session 1 subtracts 80 and commits.
Session 2 tries to subtract 80 and may get a serialization error.
Retry the whole transaction: it sees 20 and must reject the withdrawal.
*/

/* 4. INDEPENDENT EXERCISE 4 — SALLY AND JOE
   TWO SEPARATE SESSIONS REQUIRED.

Create once:
CREATE TABLE sells(shop VARCHAR(100), product VARCHAR(100), price NUMERIC(10,2));
INSERT INTO sells VALUES
('Shop A','Product 1',2.00),('Shop A','Product 2',3.00);

WITHOUT TRANSACTION:
SESSION 1 (Sally): SELECT MAX(price) FROM sells; -- 3
SESSION 2 (Joe): UPDATE sells SET price=price+2;
SESSION 1 (Sally): SELECT MIN(price) FROM sells; -- 4
Sally gets MAX=3 and MIN=4 because the data changed between queries.

FIX:
Reset: UPDATE sells SET price=price-2;

SESSION 1:
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price) FROM sells; -- 3. Pause.

SESSION 2:
UPDATE sells SET price=price+2;

SESSION 1:
SELECT MIN(price) FROM sells; -- 2
COMMIT;

Both queries use the same snapshot, so MAX >= MIN.
*/

/* 5. SELF-ASSESSMENT — ANSWERS

1. Atomicity: all operations succeed or none. Consistency: data stays
valid. Isolation: transactions do not interfere. Durability: committed
changes remain saved.
2. COMMIT saves changes; ROLLBACK cancels uncommitted changes.
3. SAVEPOINT undoes part of a transaction.
4. READ UNCOMMITTED (PostgreSQL treats it as READ COMMITTED);
READ COMMITTED (new snapshot per statement); REPEATABLE READ
(same snapshot); SERIALIZABLE (strongest isolation).
5. Dirty read is reading uncommitted data. PostgreSQL prevents it.
6. Non-repeatable read: same row has a different value when read again
because another transaction committed an update.
7. Phantom read: repeated query returns extra/missing rows.
PostgreSQL REPEATABLE READ and SERIALIZABLE prevent it.
8. READ COMMITTED allows more concurrency and usually fewer retries.
9. Transactions and isolation protect data during concurrent access.
10. Uncommitted changes are rolled back after a crash.
*/

SELECT * FROM accounts;
SELECT * FROM products;

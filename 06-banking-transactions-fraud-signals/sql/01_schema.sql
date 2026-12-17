-- 06 Banking Transactions & Fraud Signals: schema (SQLite dialect).
-- All data is synthetic; see 02_seed_data.sql for how fraud was injected.
PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS transactions;
DROP TABLE IF EXISTS accounts;

CREATE TABLE accounts (
    account_id    INTEGER PRIMARY KEY,
    customer_name TEXT NOT NULL,
    segment       TEXT NOT NULL CHECK (segment IN ('Retail','Premium','SME')),
    account_type  TEXT NOT NULL CHECK (account_type IN ('Savings','Current')),
    home_city     TEXT NOT NULL,
    opened_date   DATE NOT NULL
);

CREATE TABLE transactions (
    transaction_id    INTEGER PRIMARY KEY,
    account_id        INTEGER NOT NULL REFERENCES accounts(account_id),
    txn_ts            TIMESTAMP NOT NULL,   -- 'YYYY-MM-DD HH:MM:SS'
    amount_inr        REAL NOT NULL CHECK (amount_inr > 0),
    channel           TEXT NOT NULL CHECK (channel IN
        ('UPI','Card','POS','ATM','NetBanking')),
    merchant_category TEXT NOT NULL,
    city              TEXT NOT NULL,
    is_fraud          INTEGER NOT NULL CHECK (is_fraud IN (0,1))  -- ground-truth label
);

CREATE INDEX idx_txn_account_ts ON transactions(account_id, txn_ts);
CREATE INDEX idx_txn_ts         ON transactions(txn_ts);
CREATE INDEX idx_txn_channel    ON transactions(channel);

-- Only counters. Dates are integer UTC days since 1970-01-01.
CREATE TABLE IF NOT EXISTS daily (
    day INTEGER PRIMARY KEY,
    active INTEGER NOT NULL,
    first_seen INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS intervals (
    day INTEGER NOT NULL,
    gap INTEGER NOT NULL CHECK (gap BETWEEN 0 AND 30),
    n INTEGER NOT NULL,
    PRIMARY KEY (day, gap)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS releases (
    day INTEGER NOT NULL,
    version TEXT NOT NULL,
    n INTEGER NOT NULL,
    PRIMARY KEY (day, version)
) WITHOUT ROWID;

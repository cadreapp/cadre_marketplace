# Ledger

> Each member's account holds a balance in cents; ledger entries are recorded on statements, one statement per account and month.

## Data

```mermaid
erDiagram
  ACCOUNTS ||--o{ STATEMENTS : account_id
  STATEMENTS ||--o{ LEDGER_ENTRIES : statement_id
  ACCOUNTS {
    bigint balance_cents "check: balance_cents >= 0"
  }
  STATEMENTS {
    bigint account_id FK "unique with month"
    date month
    integer entry_count
  }
  LEDGER_ENTRIES {
    bigint statement_id FK
    bigint amount_cents
  }
```

- A balance can never go below zero: a check constraint holds it.
- The data lives in PostgreSQL (`lib/app/repo.ex`).

## Entry points

- Schemas — `lib/app/ledger/account.ex`, `lib/app/ledger/statement.ex`, `lib/app/ledger/entry.ex`
- Repo — `lib/app/repo.ex`

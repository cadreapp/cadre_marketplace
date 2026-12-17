# Ledger

> Each member's account holds a balance in cents; ledger entries are recorded on statements, one statement per account and month.

| Case | Call | Returns |
|------|------|---------|
| Move cents from one account to another | `App.Ledger.transfer/3` | `{:ok, :transferred}` |
| Record an entry on a statement | `App.Ledger.record_entry/2` | `{:ok, entry}` |

## How it works

```mermaid
sequenceDiagram
  participant C as caller
  participant L as App.Ledger
  participant DB as PostgreSQL
  C->>L: transfer(from_id, to_id, cents)
  L->>DB: lock both accounts, in id order
  L->>DB: debit the source if it holds enough
  L->>DB: credit the destination
  L-->>C: {:ok, :transferred}
```

- Both accounts are locked in id order before either balance changes.
- The source is debited only if it holds enough.

```mermaid
sequenceDiagram
  participant C as caller
  participant L as App.Ledger
  participant DB as PostgreSQL
  C->>L: record_entry(statement_id, amount_cents)
  L->>DB: insert the entry
  L->>DB: add one to the statement's entry_count
  L-->>C: {:ok, entry}
```

- An entry and its statement's `entry_count` change in one transaction.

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

## Errors

| Error | When | What is written |
|-------|------|-----------------|
| `{:error, :insufficient_funds}` | the source holds less than `cents` | nothing |
| `{:error, :same_account}` | both ids are the same account | nothing |
| `{:error, :not_found}` | either account does not exist | nothing |
| `{:error, changeset}` | `record_entry/2` names an unknown statement | nothing |

## Entry points

- Transfer and record an entry — `lib/app/ledger.ex`
- Schemas — `lib/app/ledger/account.ex`, `lib/app/ledger/statement.ex`, `lib/app/ledger/entry.ex`
- Repo — `lib/app/repo.ex`

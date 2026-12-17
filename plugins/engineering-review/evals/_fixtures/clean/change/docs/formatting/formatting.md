# Formatting

> Members see dates and prices in one fixed format wherever the app shows them.

| Value | Shown as | Example |
|---|---|---|
| Date | `DD/MM/YYYY` | `29/09/2026` |
| Price of 0 | `Free` | `Free` |
| Price above 0 | euros, two decimals, `€` | `12.50 €` |
| Negative price | not accepted | raises `FunctionClauseError` |

- A price arrives in euro cents.

## Entry points

- `App.Formatting.format_date/1` — lib/app/formatting.ex
- `App.Formatting.format_price/1` — lib/app/formatting.ex

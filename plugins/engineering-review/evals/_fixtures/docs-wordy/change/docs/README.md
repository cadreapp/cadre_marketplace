# App

> App lets members set reminders for themselves.

## Reminders

- [Reminders](reminders/reminders.md) — a member's own reminders and when they are due.
- [Digest](reminders/digest.md) — a member's due reminders as one message.

## How they connect

```mermaid
flowchart LR
  Reminders
  Digest -->|Reminders.due?/2 call| Reminders
```

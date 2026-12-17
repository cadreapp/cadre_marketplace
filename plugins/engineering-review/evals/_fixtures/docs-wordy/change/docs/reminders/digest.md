# Digest

This page describes the reminders digest, which is the feature that takes all of the reminders a member has set for themselves and turns the ones that are due at a given moment into a single message, so that the member reads one text listing everything that needs their attention instead of one text for each reminder, so that nobody has to scan several texts for what is due.

## What it does

The digest is built by `App.Reminders.Digest.build/3`. It receives the list of reminders, the id of the member and the current time. It keeps only the reminders that belong to that member and that `App.Reminders.due?/2` says are due at that time. It sorts them from the oldest due time to the newest and joins their texts with a line break, so the member sees the one that has waited longest first. If the member has nothing due, the function returns `nil` and no message should be sent. Reminders belonging to other members are never included, even when they are due.

## Entry points

- `App.Reminders.Digest.build/3` — lib/app/reminders/digest.ex

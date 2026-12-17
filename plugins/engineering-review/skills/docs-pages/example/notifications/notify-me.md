# Notify me

> A member follows a milestone or project and gets one message when it ships or finishes.

| Follow    | From             | Message                          | Ends when            |
|-----------|------------------|----------------------------------|----------------------|
| Milestone | bell on its card | "Deployed: <title> (<slug>/<n>)" | it is deployed       |
| Project   | Notify me menu   | "Finished: <name>"               | every milestone done |

- A second click on the bell, or unticking the menu item, stops following.

## How it works

```mermaid
sequenceDiagram
  participant P as ProjectLive
  participant N as Notifications
  participant R as Rollup
  participant C as CheckDeployTargets
  participant D as Dispatch
  participant W as email job
  participant Re as Resend
  P->>N: follow_milestone or follow_project
  N-->>P: row written, or NoLongerOpen
  alt milestone deployed
    R->>D: MilestoneDeployed.dispatch, in the PR's transaction
  else project finished
    C->>D: ProjectFinished.sweep, the finished pass every 2 minutes
  end
  D->>N: DELETE the subscriptions RETURNING them
  D->>W: one job per row deleted, same transaction
  W->>W: hand over to Slack delivery, or go on
  W->>Re: deliver_once, key notify-<subscription id>
```

- Rows are deleted as their message is queued: one message, ever.
- Slack when chosen and usable, email otherwise.
- A job run twice sends one email: the idempotency key is the subscription's.
- ActivityFill dispatches every milestone deployed in six months, weekly, so a missed follower hears a week late.
- A follow made after a rollback is a new row, so it gets a new message.

## Data

```mermaid
erDiagram
  MEMBERSHIPS ||--o{ NOTIFICATION_SUBSCRIPTIONS : "membership_id, cascade"
  MILESTONES ||--o{ NOTIFICATION_SUBSCRIPTIONS : "milestone_id, cascade"
  PROJECTS ||--o{ NOTIFICATION_SUBSCRIPTIONS : "project_id, cascade"
  NOTIFICATION_SUBSCRIPTIONS {
    uuid id PK
    uuid organization_id FK
    uuid membership_id FK "indexed for the cascade"
    uuid milestone_id FK "unique per membership; null for a project"
    uuid project_id FK "unique per membership; null for a milestone"
    utc_datetime_usec inserted_at "purged after six months"
  }
```

- A row follows one milestone or one project: a check constraint holds exactly one.
- Following twice keeps one row: an upsert on the unique index.
- A daily purge deletes the rows of archived targets and rows over six months old.
- A member reads and deletes only their own rows.

## Interactions

| Direction | What | Counterpart | Page |
|-----------|------|-------------|------|
| in  | `follow_milestone`, `follow_project` from the bell and the menu | Project page | `projects/project-page.md` |
| in  | `MilestoneDeployed.dispatch`, in the PR's transaction | Deploys: Rollup, ActivityFill | — |
| in  | `ProjectFinished.sweep`, the finished pass | Deploys: CheckDeployTargets | — |
| out | `SendSlackMessage` job, unique per subscription | Slack delivery | [Slack delivery](slack-delivery.md) |
| in  | email job with `"by" => "email"`, the fallback | Slack delivery | [Slack delivery](slack-delivery.md) |
| out | `deliver_once`, key `notify-<subscription id>` | Resend | — |

## Errors

| Error | When | What is written |
|-------|------|-----------------|
| `NoLongerOpen` | the milestone or project closed before the follow | nothing; the page reads the project again |
| `:not_a_member` | the member left before the job ran | nothing; the job is cancelled |
| `:gone` | the milestone, project or organization is gone | nothing; the job is cancelled |
| `{:read, module}` | a read fails | the job retries |
| Resend refuses for good | the send is rejected | a warning with status and error name; the job is cancelled |
| Resend fails for now | the send times out or is rate limited | the job retries with the mailer's backoff |

- A refusal's warning names the status, never the address.

## Entry points

- Bell on a milestone card — `lib/cadre_web/components/milestone_card.ex`
- Notify me menu — `lib/cadre_web/live/project_live.ex`
- Follow and unfollow — `lib/cadre/notifications.ex`
- Dispatch — `lib/cadre/notifications/dispatch.ex`
- Milestone deployed — `lib/cadre/notifications/milestone_deployed.ex`
- Project finished — `lib/cadre/notifications/project_finished.ex`
- The emails — `lib/cadre/notifications/workers/send_milestone_deployed_email.ex`, `send_project_finished_email.ex`
- Purge — `lib/cadre/notifications/workers/purge_subscriptions.ex`

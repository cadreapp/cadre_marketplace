# Slack delivery

> A member who chose Slack gets each Notify me message as a Slack direct message, and the email when Slack can't take it.

| Member sends theirs by | Organization's Slack       | The message goes as                 |
|------------------------|----------------------------|-------------------------------------|
| Email                  | any                        | an email                            |
| Slack                  | connected, token accepted  | a Slack direct message              |
| Slack                  | none, or its token refused | an email, until an owner connects it |
| Slack                  | does not know the address  | an email that says so               |

- Each member picks Email or Slack under Send mine by, in the Notify me menu.

## How it works

```mermaid
flowchart TD
  E[email job: read the membership] --> H{"by email in the args, notify_by email, or Slack not usable?"}
  H -- yes --> M[send the email]
  H -- no --> S[insert one SendSlackMessage; the email job completes]
  S --> C{"member still on Slack, connection usable, token readable?"}
  C -- no --> F[insert the email job with by email]
  C -- yes --> L[users.lookupByEmail, then chat.postMessage]
  L -- posted --> D[done]
  L -- users_not_found --> FN[insert the email job with not_in_slack]
  L -- token refused --> R[mark the connection refused] --> F
  L -- other Slack error --> F
  L -- temporary --> T{last attempt?}
  T -- no --> RT[retry with the mailer's backoff]
  T -- yes --> F
  F --> M
  FN --> M
```

- The Slack job is unique per subscription: an email job run twice hands over once.
- The fallback email carries `"by" => "email"`, so it never hands over again.
- A last attempt that times out or raises is discarded without falling back.
- A post whose answer was lost can post twice; accepted, as it is rare.
- A job's stored error never holds the token, an address or a Slack body.

## Data

```mermaid
erDiagram
  ORGANIZATIONS ||--o| SLACK_CONNECTIONS : "organization_id, unique"
  SLACK_CONNECTIONS {
    uuid id PK
    uuid organization_id FK
    text token_ciphertext "encrypted, never returned or broadcast"
    utc_datetime_usec added_at
    utc_datetime_usec refused_at "null while usable"
  }
```

```mermaid
stateDiagram-v2
  [*] --> Usable: an owner connects, auth.test accepts the token
  Usable --> Refused: Slack refuses the token at a send
  Refused --> Usable: an owner connects a token again
  Usable --> [*]: an owner disconnects
  Refused --> [*]: an owner disconnects
```

- Slack is usable while the row exists and `refused_at` is null.
- A member's choice is `memberships.notify_by`: email, the default, or slack.
- A Slack choice is kept while Slack is not usable, and applies again once it is.
- A second refusal keeps the first time: the mark runs only while `refused_at` is null.
- Connecting, marking refused and disconnecting broadcast the id alone on `slack_connections:changed`.

## Interactions

| Direction | What | Counterpart | Page |
|-----------|------|-------------|------|
| in  | `SendSlackMessage` job, unique per subscription | Notify me | [Notify me](notify-me.md) |
| out | email job with `"by" => "email"`, the fallback | Notify me | [Notify me](notify-me.md) |
| in  | `ConnectSlack.run`, `disconnect_slack` | Setup page | `setup/setup-page.md` |
| in  | `send_mine_by`, `my_delivery` | Project page | `projects/project-page.md` |
| out | `slack_connections:changed` broadcast | Setup page, Project page | `setup/setup-page.md` |
| out | `users.lookupByEmail`, `chat.postMessage` | Slack Web API | — |

## Errors

| Error | When | What is written |
|-------|------|-----------------|
| `:forbidden` | anyone but an owner connects or disconnects | nothing |
| `:not_a_bot_token` | the pasted token does not start with `xoxb-` | nothing |
| `:refused`, `:unreachable` | `auth.test` refuses the token, or fails | nothing; a connection being replaced keeps its token |
| `:slack_not_connected` | Slack stopped being usable before Send mine by | nothing; the page reads the choice again |
| `users_not_found` | Slack does not know the member's address | an email job with `not_in_slack` |
| token refused at a send | Slack refuses the bot token | `refused_at` set, then an email job |
| `{:slack, reason}` | Slack is unreachable, rate limited or failing for now | the job retries, then an email job |

## Entry points

- Connect and disconnect — `lib/cadre/notifications/connect_slack.ex`, `lib/cadre/notifications.ex`
- Send mine by — `lib/cadre/notifications.ex` (`send_mine_by/2`, `my_delivery/1`)
- The hand-over — `lib/cadre/notifications/delivery.ex`
- The Slack job — `lib/cadre/notifications/workers/send_slack_message.ex`
- The message and the client — `lib/cadre/notifications/slack_message.ex`, `slack.ex`
- Setup's Slack part — `lib/cadre_web/components/setup_components/slack.ex`

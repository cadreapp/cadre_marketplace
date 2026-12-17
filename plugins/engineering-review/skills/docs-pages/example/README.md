# Cadre

> Cadre shows where every milestone stands, on every repo, in deploy order.

## Notifications

- [Notify me](notifications/notify-me.md) — follow a milestone or project, get one message when it ships.
- [Slack delivery](notifications/slack-delivery.md) — Notify me messages as Slack direct messages, email as the fallback.

## How they connect

```mermaid
flowchart LR
  ProjectPage[Project page] -->|follow_milestone, follow_project| NotifyMe[Notify me]
  Deploys -->|MilestoneDeployed.dispatch, ProjectFinished.sweep| NotifyMe
  NotifyMe -->|SendSlackMessage job| SlackDelivery[Slack delivery]
  SlackDelivery -->|email job with by email| NotifyMe
  NotifyMe -->|deliver_once| Resend
  ProjectPage -->|send_mine_by, my_delivery| SlackDelivery
  SetupPage[Setup page] -->|ConnectSlack.run, disconnect_slack| SlackDelivery
  SlackDelivery -->|slack_connections:changed broadcast| SetupPage
  SlackDelivery -->|slack_connections:changed broadcast| ProjectPage
  SlackDelivery -->|users.lookupByEmail, chat.postMessage| SlackAPI[Slack Web API]
```

- Notify me and Slack delivery hand a message to each other by inserting a job.

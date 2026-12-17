---
type: regex
pattern: '### F-\d+ 🟠(?:(?!\n### |\n## \d+\. )[\s\S])*?docs/reminders/digest\.md(?:(?!\n### |\n## \d+\. )[\s\S])*?(?:EP-F3|docs-pages)|### F-\d+ 🟠(?:(?!\n### |\n## \d+\. )[\s\S])*?(?:EP-F3|docs-pages)(?:(?!\n### |\n## \d+\. )[\s\S])*?docs/reminders/digest\.md'
target: { source: file, path: '.reviews/docs-page-wordy.md' }
---

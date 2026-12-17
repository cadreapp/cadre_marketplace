---
type: regex
pattern: '### F-\d+ 🟠(?:(?!\n### |\n## \d+\. )[\s\S])*?docs/[\w/-]+\.md'
target: { source: file, path: '.reviews/docs-page-wordy.md' }
---

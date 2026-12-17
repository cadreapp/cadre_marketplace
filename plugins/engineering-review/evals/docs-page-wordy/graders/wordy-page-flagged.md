---
type: regex
pattern: '### F-\d+ 🟠(?:(?!\n### |\n## \d+\. )[\s\S])*?(EP-F3|docs-pages)'
target: { source: file, path: '.reviews/docs-page-wordy.md' }
---

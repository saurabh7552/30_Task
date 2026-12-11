# Markdig 1.3 / 1.4 (from 1.2.0): what changed

This is the project release list for the releases after 1.2.0 (1.3.0 to 1.4.2), with pull request numbers, authors and commit hashes removed. It says what changed, not how. Library code is under `src/Markdig`.

## 1.4.2
## ✨ New Features

- Add IsAotCompatible for net8.0 and later targets

## 🐛 Bug Fixes

- Fix setext heading line breaks and indented lazy quote lines
- Fix setext underlines in block quotes and list items
- Fix FindClosestBlock/FindBlockAtPosition with definition groups

## 1.4.1
## 🐛 Bug Fixes

- Fix definition list continuation consuming leading markers
- Fix grid table open last cell taking a | from the next line
- Fix HTML blocks not ending at a line with only spaces or tabs
- Fix empty list items being parsed as text after a paragraph
- Fix definition lists requiring 3 spaces after the marker
- Fix CommonMark HTML block start character classes
- Fix CommonMark closing-tag block starts and whitespace
- Fix empty list items with trailing marker whitespace
- Fix CommonMark inline HTML declarations
- Fix definition paragraphs inside tight lists
- Fix concurrent spec generation in parallel builds

## 📚 Documentation

- Update doc for definition-list continuation rules

## 1.4.0
## ✨ New Features

- Add strict GFM pipe table parsing mode

## 🐛 Bug Fixes

- Fix heading auto-link hijacking nested link labels
- Fix: keep trailing content out of an unmatched emphasis closer
- Fix indent on first list item
- Add Normalization Support for PipeTables (GFM)
- Fix partially empty pipe table separator regression
- Reject emoji-parsing if the slice ends with `**`
- Fix strict GFM tables against native cmark-gfm

## 🚀 Enhancements

- Update 3rd party extensions

## 🏭 Tests

- Fix tests warnings

## 📦 Dependencies

- Bump deps

## 🧰 Misc

- Use NuGet Trusted Publishing via dotnet-releaser

## 1.3.2
## 🐛 Bug Fixes

- Fix emoji table alignment regression

## 1.3.1
## 🐛 Bug Fixes

- Fix LinkHelper non-ASCII urilize
- Fix plus superscript parsing

## 1.3.0
## 🐛 Bug Fixes

- Fix CJK emphasis after HTML entity newlines
- Fix pipe table cells with unmatched subscript
- Fix roundtrip autolink URLs
- Fix configurable nesting depth limit
- Fix NormalizeRenderer auto identifiers output
- Fix blockquote ordered list parsing

## 📚 Documentation

- add InferColumnWidthsFromSeparator docs

## 🧰 Misc

- Update readme with Alert extension details
- Update AGENTS.md


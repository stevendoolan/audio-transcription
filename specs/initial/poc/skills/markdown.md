---
name: markdown
description: Use this skill when writing, reviewing, or modifying Markdown files — covers formatting, structure, headings, lists, code blocks, tables, and documentation organisation. Triggers on keywords like "markdown", ".md", "md", "md file", "README", "documentation", "GFM", "CommonMark".
version: 1.0.0
---

# Code Standards for Markdown
---
## General Standards
- Follow CommonMark and GitHub Flavored Markdown (GFM) specifications.
- Use consistent formatting throughout the document.
- Keep documents well-structured and easy to navigate.
- Use UTF-8 encoding for all markdown files.

## Document Structure
- Always start with a level 1 heading (`#`) as the document title.
- Use a logical heading hierarchy (don't skip levels, e.g., don't jump from `#` to `###`).
- Use descriptive headings that clearly indicate the content of each section.
- Include a table of contents for documents longer than 300 lines.
- Use horizontal rules (`---`) sparingly to separate major sections.

## Headings
- Use ATX-style headings (`#`) instead of Setext-style (`===` or `---`).
- Include a space after the hash symbols (e.g., `# Heading` not `#Heading`).
- Use sentence case for headings unless referring to proper nouns or technical terms.
- Avoid punctuation at the end of headings unless it's a question mark.
- Keep headings concise and descriptive.

Example:
```markdown
# Main title

## Section heading

### Subsection heading
```

## Paragraphs and Line Breaks
- Use a blank line to separate paragraphs.
- Avoid trailing spaces for line breaks; use `<br>` when necessary.
- Keep line length reasonable (80-120 characters) for better readability in plain text editors.
- Use soft wrapping instead of hard line breaks within paragraphs.

## Emphasis
- Use asterisks (`*`) for emphasis instead of underscores (`_`).
- Use single asterisks for *italic* text: `*italic*`.
- Use double asterisks for **bold** text: `**bold**`.
- Use triple asterisks for ***bold and italic*** text: `***bold and italic***`.
- Avoid overusing emphasis; reserve it for truly important content.

## Lists

### Unordered Lists
- Use hyphens (`-`) for unordered list items for consistency.
- Include a space after the list marker.
- Use consistent indentation (2 or 4 spaces) for nested lists.
- Add a blank line before and after lists.

Example:
```markdown
- First item
- Second item
  - Nested item
  - Another nested item
- Third item
```

### Ordered Lists
- Use explicit numbering (1, 2, 3, etc.) for ordered list items instead of auto-numbering.
- Include a space after the period.
- Use consistent indentation for nested lists.
- Add a blank line before and after lists.

Example:
```markdown
1. First step
2. Second step
   1. Sub-step
   2. Another sub-step
3. Third step
```

## Links
- Use descriptive link text that makes sense out of context.
- Avoid generic link text like "click here" or "read more".
- Use reference-style links for repeated URLs or when it improves readability.
- Ensure all links are valid and up-to-date.
- Use relative links for internal documentation references.

Example:
```markdown
[descriptive link text](https://example.com)

[reference link][ref-id]

[ref-id]: https://example.com "Optional title"
```

## Images
- Always include descriptive alt text for accessibility.
- Use relative paths for images stored in the repository.
- Include image dimensions if they improve layout consistency.
- Provide a fallback or description for complex images.

Example:
```markdown
![Descriptive alt text](path/to/image.png)

![Diagram showing architecture](./images/architecture.png "System Architecture")
```

## Code

### Inline Code
- Use single backticks for inline code, commands, file names, and technical terms.
- Don't use code formatting for emphasis.

Example:
```markdown
Use the `git commit` command to save changes.

The `package.json` file contains dependencies.
```

### Code Blocks
- Use fenced code blocks with triple backticks.
- Always specify the language identifier for syntax highlighting.
- Include code examples that are complete and runnable when possible.
- Add comments to explain complex code sections.
- Keep code examples concise and focused on the relevant parts.

Example:
````markdown
```javascript
function greet(name) {
  return `Hello, ${name}!`;
}
```

```bash
npm install
npm start
```
````

## Tables
- Use pipe (`|`) characters to create tables.
- Include header rows with separator lines using hyphens.
- **Start each row with a single `|`, never `||`.** A double pipe at the start of a row creates an empty leading cell in GitHub Flavored Markdown and shifts every column one to the right. The same applies at the end of a row — close with a single `|`.
- **Align all pipe characters vertically** — pad cell content with spaces so every `|` in a column lines up across all rows, including the header and separator rows. The widest cell in each column sets the column width.
- Keep tables simple; consider alternatives for complex data.
- Add blank lines before and after tables.

Example:
```markdown
| Header 1          | Header 2 | Header 3 |
|-------------------|----------|----------|
| Row 1             | Data     | Data     |
| Row 2 longer text | Data     | Data     |
```

### Table Alignment
- Use colons in separator lines for column alignment:
  - Left-aligned: `|:---------|`
  - Center-aligned: `|:--------:|`
  - Right-aligned: `|---------:|`

## Diagrams
- We prefer Mermaid diagrams.
- Never write ASCII diagrams.

Example:
````markdown
```mermaid
flowchart TD
    A[Service A] --> B[Service B]
    A --> C[(Database)]
```
````

## Blockquotes
- Use `>` for blockquotes.
- Include a space after the `>` character.
- Use for quotes, important notes, or callouts.
- Avoid nesting blockquotes more than 2 levels deep.

Example:
```markdown
> This is a blockquote.
> It can span multiple lines.
```

## Task Lists
- Use `- [ ]` for unchecked tasks and `- [x]` for checked tasks.
- Include a space after the brackets.
- Use for action items, checklists, or progress tracking.

Example:
```markdown
- [x] Completed task
- [ ] Pending task
- [ ] Another pending task
```

## Front Matter
- Front matter is only used for GitHub Copilot custom instructions with the `applyTo` property.
- Do not use front matter for normal markdown documents.
- Keep front matter at the very beginning of the document when required.

Example (GitHub Copilot custom instructions only):
```markdown
---
applyTo: "**/*.md"
---
```

## Special Elements

### Footnotes
- Use `[^1]` syntax for footnotes when supported.
- Place footnote definitions at the end of the document.

Example:
```markdown
Here's a sentence with a footnote.[^1]

[^1]: This is the footnote content.
```

### HTML
- Avoid HTML in markdown when possible.
- Use HTML only for features not supported by markdown (e.g., complex tables, specific styling).
- Keep HTML minimal and well-formed.
- Ensure HTML doesn't break markdown rendering.

## Comments
- Use HTML comments for notes that shouldn't be rendered.
- Use comments sparingly and only for important annotations.

Example:
```markdown
<!-- This is a comment that won't be rendered -->
```

## Naming Conventions
- Use lowercase with hyphens for markdown file names (e.g., `getting-started.md`).
- Use descriptive file names that reflect the content.
- Avoid spaces and special characters in file names.
- Use `.md` extension for markdown files.

## Best Practices
- Proofread for spelling and grammar errors.
- Use consistent terminology throughout the document.
- Include examples to illustrate complex concepts.
- Keep documents up-to-date and review regularly.
- Use anchors for cross-references within long documents.
- Validate markdown rendering in target environments.
- Avoid overly long documents; split into multiple files when appropriate.
- Use semantic line breaks at natural points (after sentences or clauses).
- Ensure accessibility by using proper heading structure and alt text.

## README Files
- Every project should have a `README.md` file in the root directory.
- Include the following sections in README files:
  - Project title and brief description
  - Installation instructions
  - Usage examples
  - Configuration options
  - Contact or support information
- Keep README content current and accurate.
- Add badges for build status, coverage, version, etc., when relevant.

## Documentation Organization
- Use a consistent folder structure for documentation.
- Group related documents together.
- Create an index or navigation document for large documentation sets.
- Use clear, hierarchical organization.

### Multi-Page Navigation
When splitting documentation into multiple pages, add navigation links at both the top and bottom of each page:
- Use `←` and `→` arrows (not `<` and `>`).
- Use "Back to Index" for the index link.
- Add a `---` horizontal rule between navigation and content.

Patterns:
```markdown
<!-- First page -->
[← Back to Index](../README.md) | [Next: Title →](next.md)

<!-- Middle pages -->
[← Previous: Title](prev.md) | [Back to Index](../README.md) | [Next: Title →](next.md)

<!-- Last page -->
[← Previous: Title](prev.md) | [Back to Index](../README.md)
```

## Linting and Validation
- Use markdown linters (e.g., markdownlint) to enforce consistency.
- Fix linting errors before committing.
- Configure linting rules to match project standards.
- Validate links regularly to catch broken references.

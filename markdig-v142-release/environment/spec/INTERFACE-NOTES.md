# Names the checking code uses

- `PipeTableOptions.UseGfmRules` (bool, default `false`): when set through `UsePipeTables(new PipeTableOptions { UseGfmRules = true })`, pipe tables are parsed by GitHub Flavored Markdown's table rules (strict mode); `examples/` has some of the expected behaviour.
- `TableColumnDefinition.SeparatorDashCount` (`int?`, assembly-internal): set only when the table is parsed with `PipeTableOptions.InferColumnWidthsFromSeparator = true`; it is then the number of dashes in that column's separator cell (0 for an empty separator cell). Otherwise it is `null`. The normalizing renderer writes that many dashes, and the standard 3 dashes when it is `null` (so without width inference `| --- | --------- |` and `| --- | |` are both normalized to `| --- | --- |`; with width inference an empty separator cell stays empty). Assigning a different `Width` to the column resets it to `null`; assigning the same value keeps it.
- `MarkdownPipelineBuilder.MaximumNestingDepth` (public getter and setter; a value of zero or less throws `ArgumentOutOfRangeException`) and `MarkdownPipeline.MaximumNestingDepth` (public getter, assembly-internal setter): the nesting depth limit; deeper input throws an `ArgumentException` whose message contains "depth limit".
- `NormalizeRenderer.PushHangingIndent(string marker)`: writes `marker` once at the start of the next line, then indents continuation lines with spaces of the same length; it composes with `PushIndent`/`PopIndent` (pop once for each push). A `null` marker throws `ArgumentNullException` with parameter name `marker` and leaves the renderer unchanged.
- The existing `NormalizeRenderer.PushIndent(string[] lineSpecific)` also rejects `null`: it throws `ArgumentNullException` with parameter name `lineSpecific` and leaves the renderer's indent state unchanged.

# Behaviour details the checks rely on

## Emoji and smileys next to emphasis ("Reject emoji-parsing if the slice ends with `**`")

The release note names one case; the rule that 1.4.2 implements is general. With `UseEmojiAndSmiley()`, a shortcode or smiley whose text contains a character that an active emphasis parser uses as a delimiter (`*` and `_`, and with `UseEmphasisExtras` also `~`, `+`, `=`, `^`) is not decided when it is first seen. Emphasis is resolved first, exactly as it would be without the emoji extension: the emphasis inlines (delimiter character, count and source span) are the same with and without emoji. The emoji is then produced only if the delimiter characters it needs were left unmatched by emphasis; the longest such mapping wins. Examples with the default mappings (`:*` is the smiley 😗):

- `:*` gives 😗, `(:*)` gives `(😗)`, `:**` gives `😗*`, `:***` gives `😗**`, `:*text` gives `😗text`, `:* :* **:** :*` gives `😗 😗 <strong>:</strong> 😗`.
- `*:*` gives `<em>:</em>`, `**:**` gives `<strong>:</strong>`, `*text :* more*` gives `<em>text :</em> more*`, `:*text*` gives `:<em>text</em>`, `**:***` gives `<strong>:</strong>*`.
- Shortcodes and smileys without delimiter characters are unchanged inside emphasis: `*:kissing:*` gives `<em>😗</em>`, `**:)**` gives `<strong>😃</strong>`.
- Escaped delimiters and code spans are never part of an emoji (`*text :\*` gives `*text :*`; `` `*text :*` `` stays code), and emphasis and emoji stay within links, image descriptions and table cells.
- With custom mappings for `:_ :~ :+ := :^` and the matching emphasis extras, `_text):_`, `~~text):~~`, `++text):++`, `==text):==` and `^text):^` give emphasis, while the lone shortcodes still give emoji. A custom mapping that consists only of delimiter characters (for example `*`) still overrides emphasis.
- When the emphasis parser is removed from the pipeline, or smileys are disabled (`enableSmileys: false`), nothing is deferred: emoji are matched as before, and `:*` is plain text without smileys.
- A deferred emoji keeps the source location of its match (`Span`, `Line`, `Column`, `Match` = `:*`), and the literals around it keep spans that match their text. Plain-text and normalize output see the resolved result (`*text):* :*` normalizes to `*text):* 😗`).
- Generic attributes (`{.class}`) bind to the emphasis delimiter even if it ends up unmatched: `:*{.kiss}` gives `<p>😗</p>`, while `:kissing:{.kiss}` gives `<p class="kiss">😗</p>` and `*text):*{.label}` gives `<p><em class="label">text):</em></p>`.

## Pipe tables

- Default (non-GFM) mode, "partially empty separator regression": a separator row may have empty or whitespace-only cells as long as it has at least one dash cell (`| --- | | --- |`, `||---|---|`, `|---||---|`); the table is built, and an empty separator cell is a column without alignment (width 0 when widths are inferred).
- Strict mode (`UseGfmRules`) follows native cmark-gfm also where the GFM specification text is silent:
  - A paragraph gets only one attempt to become a table: if its first header/separator pair fails (for example the separator has a different number of cells than the header row), no later line pair of the same paragraph starts a table.
  - A line that is a list item (such as `- | -`) is not a separator row; such input renders as it does without tables.
  - A body line that is only `|` ends the table; it and the lines after it form a normal paragraph.
  - Rows are limited to 65535 cells (`ushort.MaxValue`): a header row with more cells does not start a table, and a longer body row is not added to the table.
  - Right after a pipe, ASCII whitespace (space, tab, vertical tab `\v`, form feed `\f`) is skipped; trimming at the end of a cell removes only spaces and tabs. Unicode spaces such as U+00A0 or U+2003 are kept on both sides of the cell text, and a trailing `\v` or `\f` is kept.

## Other fixes

- `LinkHelper.Urilize(text, allowOnlyAscii: false)` keeps non-ASCII letters (lower-cased) instead of transliterating them: `Düsseldorf` gives `düsseldorf`, `København` gives `københavn`, `-fr-ø` gives `fr-ø`. Transliteration of German and Scandinavian letters applies only when `allowOnlyAscii` is `true`.
- A list item that starts with a blank line ends at the next blank line (CommonMark example 280), also with definition lists: `-` followed by a blank line and then an indented `term` / `:   definition` gives an empty list item followed by the definition list (`<ul>\n<li></li>\n</ul>\n<dl>...`), not a definition list inside the item.

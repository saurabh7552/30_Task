# jsoup 1.22 / 1.23 (from 1.21.2): what changed

This is the project changelog for the releases after 1.21.2, with issue links removed. It says what changed, not how. Library code is under `src/main/java`.

## 1.23.2 (2026-Aug-26)

### Improvements
* Improved consecutive `StreamParser.selectFirst(...)` calls during progressive parsing, so later matches are returned with their parsed contents when earlier selections had left them as parser lookahead. E.g., given `<title>One</title><p id=hit>Full</p><p>Next</p>`, selecting `title` and then `#hit` now advances the partial lookahead and returns `<p id="hit">Full</p>`, rather than returning an empty `<p id="hit"></p>` before its content is parsed. The updated readiness tracking follows StreamParser's normal emission order across implicit HTML structure and parser recovery.
* Improved XML parser performance and memory use for documents with many nested namespace declarations by recording namespace changes within each element scope.
* Improved `W3CDom` conversion performance for documents with many nested namespace declarations. The W3C converter now uses the same optimized namespace tracking as the XML parser.
* Improved `W3CDom` XML conversion to retain processing instructions, comments outside the root element, and CDATA sections, which were previously dropped or converted to text.
* DOM mutation methods, including child insertion and replacement, now reject operations that would create a cycle, such as making a node its own child or moving an ancestor beneath a descendant.
* Added `Elements#before(Node)`, `after(Node)`, `prepend(Node)`, and `append(Node)` to match the existing HTML string methods.
* Large file-backed uploads through `Connection.requestBodyStream(InputStream)` now stream directly with the JDK `HttpClient` on Java 11+, rather than being loaded fully into memory first.
* Extended Java 11+ HTTP client reuse from requests sharing a `Jsoup.newSession()` to ordinary `Jsoup.connect(...)` calls, reducing transport thread and connection setup churn under sustained request loads. Sessions with custom authentication or SSL contexts continue to use their own client.

### Changes
* Aligned the XML parser stack depth and lookups to the configured maximum, which now defaults to 512 for both HTML and XML. Use `Parser#setMaxDepth(int)` to configure.

### Bug Fixes
* Fixed `W3CDom` namespace conversion in several cases:
  * Namespace declarations and prefixed attributes now carry the correct namespace URI, so namespace-aware DOM lookups work as expected.
  * Attributes added after parsing, or included through subtree conversion, now use inherited prefix declarations.
  * Namespace declarations now apply regardless of attribute order, and an empty declaration shadows an inherited binding only within its scope.
  * With namespace awareness disabled, inherited and undeclared prefixes now receive the declarations needed for XML serialization.
  * Valid HTML names that are not XML QNames, such as `a:b:c`, are normalized. Attributes that still cannot be represented are skipped, and unrepresentable elements no longer change the surrounding tree.
* Fixed `W3CDom` conversion of programmatically created or renamed elements whose names can be represented in a jsoup HTML DOM but are not valid XML names, such as `1abc`. These names are now normalized (e.g. `_1abc`) instead of causing a `NullPointerException`.
* Fixed XML doctype serialization when a system identifier contains a double quote, which could otherwise produce invalid XML.
* XML serialization now repairs element and attribute names that start with an invalid character, rather than outputting `null` elements or dropping attributes. For example, an attribute named `1a` is written as `_1a`. Additional leading underscores keep repaired attribute names unique if they conflict with another attribute.
* Supplementary Unicode characters are now escaped correctly when serializing with non-UTF, non-ASCII output charsets such as ISO-8859-1. Previously, characters could be emitted unescaped when their low 16-bit value was representable by the configured charset, causing replacement or corruption when the output was encoded.
* Fixed the JDK `HttpClient` implementation to accept responses missing a `Content-Type` header, matching the `HttpURLConnection` implementation.
* Fixed HTTP response content-type matching to handle media types case-insensitively and recognize structured `+xml` suffixes, including vendor-specific media types.
* HTTP request URL normalization now percent-encodes ASCII control characters, DEL, and embedded fragment delimiters, keeping normalized URLs valid for HTTP requests while preserving existing escapes.
* Corrected multipart form encoding to percent-escape CR and LF in field names and filenames, matching the HTML form submission specification. Multipart file content-types containing CR or LF are now rejected with a `ValidationException`.
* Aligned trailing comment placement with the HTML specification: comments after `</body>` remain children of the `html` element, while comments after `</html>` remain children of the document.
* When using the optional `re2j` regular expression engine, memory allocation errors caused by complex selector patterns at match time are now normalized to a `ValidationException` with a `Pattern complexity error` message.
* Fixed parsing of malformed SVG and MathML content so that breakout HTML tags are placed according to the HTML specification.
* Fixed deeply nested malformed HTML parsing that could lose the document body because stack lookups did not align to the configured maximum parser depth.
* Aligned RCDATA, RAWTEXT, and script-data parsing with the HTML specification: malformed end tags no longer consume following markup, unclosed `title`/`textarea` content stays text through EOF, and custom text tags match exact names.
* Improved URL validation during HTTP/HTTPS URL resolution and cleaning; resolved URLs without a host are now rejected instead of being accepted based only on their scheme prefix, aligning to RFC 9110. Valid relative links and non-HTTP(S) schemes are unchanged.
* Redirects with malformed single-slash HTTP locations now use standard URL resolution to align with browsers.
* Template fragment parsing now handles unmatched `</template>` tags without throwing a `ValidationException`.
* Improved source tracking for adopted formatting elements and malformed markup ending at EOF.

## 1.23.1 (2026-Jul-30)

### Improvements
* Reduced retained memory when parsing with source position tracking enabled (`Parser#setTrackPosition(true)`). Source ranges are now stored in compact parser-owned span records instead of node and attribute user data, and `Position` objects are created lazily when source ranges are read. This cuts tracked DOM retained size by about 50-60% on representative benchmark documents, while keeping `Node#sourceRange()`, `Element#endSourceRange()`, and `Attribute#sourceRange()` behavior intact.
* Added `Element#classList()`, an immutable snapshot of an element's class names in attribute order. Use `hasClass()` when you just need to test for one class, `classList()` when you want to read or iterate classes without needing a mutable result, and `classNames()` when you want the existing mutable, deduplicated set that can be written back with `classNames(Set)`. The class APIs now share an HTML-whitespace scanner, which also makes `classNames()` faster and lighter on allocation, especially when walking many elements without class names.
* Aligned HTML parser scope classification with the current HTML spec for `select`, `foreignObject`, and `template`.
* Simplified the HTML tree builder's scope, implied-end-tag, and special-element checks by caching parser-only options on Tag. That improves HTML parser throughput by about 10% on small inputs and up to about 30% on larger inputs in the benchmark fixtures.
* Improved HTML parser throughput stability by making hot tokeniser scan paths compile more predictably.
* `<noscript>` fallback markup is now parsed into an inspectable DOM subtree in both the document head and body. The fallback acts as a contained parsing island, so malformed markup cannot disrupt the surrounding document structure, while normal HTML tokenization still applies within it. This also improves round-trip serialization.
* Improved redirect credential handling as a defense-in-depth measure: explicit authorization headers and request cookies are no longer forwarded across origins, reducing exposure through open redirects and aligning with HTTP guidance. Cookies managed by a `CookieStore` continue to follow their configured scope.
* Elements can now append their outer HTML, including their own tags, directly to an `Appendable` with `Node#outerHtml(Appendable)`, without first creating a `String`. This complements `Element#html(Appendable)`, which appends inner HTML only.
* Aligned CDATA tokenization with the HTML spec: CDATA syntax in HTML content is parsed as a bogus comment, while it remains supported in SVG, MathML, and XML. Also improved namespace-aware fragment parsing so SVG and MathML contexts, HTML integration points, and context-sensitive tokenizer states are handled correctly.
* When using the optional `re2j` regular expression engine, stack overflows caused by complex selector patterns are now normalized to a `ValidationException` with a `Pattern complexity error` message.

### Bug Fixes
* Fixed HTML parsing of mixed-case RCDATA end tags after tag-shaped text. For example, `<title><p>Foo</TiTLE>` and `<textarea><img src=x></TeXtArEa>` now keep the tag-shaped content as text instead of promoting it to markup.
* Fixed `W3CDom` XML conversion so plain XML elements don't serialize with the reserved XML namespace as the default namespace. Explicit XML namespaces and `xml:*` attributes are still preserved.
* Preserve control characters in parsed tag names
* Updated HTTP redirects to follow the specification: 307 and 308 preserve the request method and content, 301 and 302 only change POST to GET, and `Location` is followed only for 301, 302, 303, 307, and 308 responses. Streamed request bodies are not buffered; if an automatic redirect requires replaying one, execution fails, so the caller can resend with a fresh stream.
* Corrected the Cleaner's same-site link detection to compare hostnames rather than URL prefixes when applying `rel=nofollow`.

### Build Changes
* Cleaned up the Maven build for the multi-release JAR so Java 8 and Java 11+ sources compile as separate source sets. This avoids spurious Java 8 compiler warnings from newer-language overlay sources, keeps long-running parser checks behind an explicit profile, and preserves the same published artifacts and runtime behavior.
* Improved parallelism and tuned timing in our integration tests, so that a full `mvn clean verify` drops from ~ 1m18s to ~ 21 seconds. 

## 1.22.2 (2026-Apr-20)

### Improvements
* Expanded and clarified `NodeTraversor` support for in-place DOM rewrites during `NodeVisitor.head()`. Current-node edits such as `remove`, `replace`, and `unwrap` now recover more predictably, while traversal stays within the original root subtree. This makes single-pass tree cleanup and normalization visitors easier to write, for example when unwrapping presentational elements or replacing text nodes as you walk the DOM.
* Documentation: clarified that a configured `Cleaner` may be reused across concurrent threads, and that shared `Safelist` instances should not be mutated while in use.
* Updated the default HTML `TagSet` for current HTML elements: added `dialog`, `search`, `picture`, and `slot`; made `ins`, `del`, `button`, `audio`, `video`, and `canvas` inline by default (`Tag#isInline()`, aligned to phrasing content in the spec); and added readable `Element.text()` boundaries for controls and embedded objects via the new `Tag.TextBoundary` option. This improves pretty-printing and keeps normalized text from running adjacent words together.

### Bug Fixes
* Android (R8/ProGuard): added a rule to ignore the optional `re2j` dependency when not present.
* Fixed a `NodeTraversor` regression in 1.21.2 where removing or replacing the current node during `head()` could revisit the replacement node and loop indefinitely. The traversal docs now also clarify which inserted nodes are visited in the current pass.
* Parsing during charset sniffing no longer fails if an advisory `available()` call throws `IOException`, as seen on JDK 8 `HttpURLConnection`.
* `Cleaner` no longer makes relative URL attributes in the input document absolute when cleaning or validating a `Document`. URL normalization now applies only to the cleaned output, and `Safelist.isSafeAttribute()` is side effect free.
* `Cleaner` no longer duplicates enforced attributes when the input `Document` preserves attribute case. A case-variant source attribute is now replaced by the enforced attribute in the cleaned output.
* If a per-request SOCKS proxy is configured, jsoup now avoids using the JDK `HttpClient`, because the JDK would silently ignore that proxy and attempt to connect directly. Those requests now fall back to the legacy `HttpURLConnection` transport instead, which does support SOCKS.
* `Connection.Response.streamParser()` and `DataUtil.streamParser(Path, ...)` could fail on small inputs without a declared charset, if the initial 5 KB charset sniff fully consumed the input and closed it before the stream parse began.
* In XML mode, doctypes with an internal subset, such as `<!DOCTYPE root [<!ENTITY name "value">]>`, now round-trip correctly. The subset is preserved as raw text only; entities are not expanded and external DTDs are not loaded.

### Build Changes
* Migrated the integration test server from Jetty to Netty, which actively maintains support for our minimum JDK target (8).

## 1.22.1 (2026-Jan-01)

### Improvements
* Added support for using the `re2j` regular expression engine for regex-based CSS selectors (e.g. `[attr~=regex]`, `:matches(regex)`), which ensures linear-time performance for regex evaluation. This allows safer handling of arbitrary user-supplied query regexes. To enable, add the `com.google.re2j` dependency to your classpath, e.g.:
```xml
  <dependency>
    <groupId>com.google.re2j</groupId>
    <artifactId>re2j</artifactId>
    <version>1.8</version>
  </dependency>
 ```
  (If you already have that dependency in your classpath, but you want to keep using the Java regex engine, you can disable re2j via `System.setProperty("jsoup.useRe2j", "false")`.) You can confirm that the re2j engine has been enabled correctly by calling `org.jsoup.helper.Regex.usingRe2j()`.

* Added an instance method `Parser#unescape(String, boolean)` that unescapes HTML entities using the parser's configuration (e.g. to support error tracking), complementing the existing static utility `Parser.unescapeEntities(String, boolean)`.
* Added a configurable maximum parser depth (to limit the number of open elements on stack) to both HTML and XML parsers. The HTML parser now defaults to a depth of 512 to match browser behavior, and protect against unbounded stack growth, while the XML parser keeps unlimited depth by default, but can opt into a limit via `org.jsoup.parser.Parser#setMaxDepth`.
* Build: added CI coverage for JDK 25
* Build: added a CI fuzzer for contextual fragment parsing (in addition to existing full body HTML and XML fuzzers). oss-fuzz #14041

### Changes
* Set a removal schedule of jsoup 1.24.1 for previously deprecated APIs.

### Bug Fixes
* Previously cached child `Elements` of an `Element` were not correctly invalidated in `Node#replaceWith(Node)`, which could lead to incorrect results when subsequently calling `Element#children()`.
* Attribute selector values are now compared literally without trimming. Previously, jsoup trimmed whitespace from selector values and from element attribute values, which could cause mismatches with browser behavior (e.g. `[attr=" foo "]`). Now matches align with the CSS specification and browser engines.
* When using the JDK HttpClient, any system default proxy (`ProxySelector.getDefault()`) was ignored. Now, the system proxy is used if a per-request proxy is not set.,
* A `ValidationException` could be thrown in the adoption agency algorithm with particularly broken input. Now logged as a parse error.
* Null characters in the HTML body were not consistently removed; and in foreign content were not correctly replaced.
* An `IndexOutOfBoundsException` could be thrown when parsing a body fragment with crafted input. Now logged as a parse error.,
* When using StructuralEvaluators (e.g., a `parent child` selector) across many retained threads, their memoized results could also be retained, increasing memory use. These results are now cleared immediately after use, reducing overall memory consumption.
* Cloning a `Parser` now preserves any custom `TagSet` applied to the parser.,
* Custom tags marked as `Tag.Void` now parse and serialize like the built-in void elements: they no longer consume following content, and the XML serializer emits the expected self-closing form.
* The `<br>` element is once again classified as an inline tag (`Tag.isBlock() == false`), matching common developer expectations and its role as phrasing content in HTML, while pretty-printing and text extraction continue to treat it as a line break in the rendered output.,
* Fixed an intermittent truncation issue when fetching and parsing remote documents via `Jsoup.connect(url).get()`. On responses without a charset header, the initial charset sniff could sometimes (depending on buffering / `available()` behavior) be mistaken for end-of-stream and a partial parse reused, dropping trailing content.
* `TagSet` copies no longer mutate their template during lazy lookups, preventing cross-thread `ConcurrentModificationException` when parsing with shared sessions.
* Fixed parsing of `<svg>` `foreignObject` content nested within a `<p>`, which could incorrectly move the HTML subtree outside the SVG.

### Internal Changes
* Deprecated internal helper `org.jsoup.internal.Functions` (for removal in v1.23.1). This was previously used to support older Android API levels without full `java.util.function` coverage; jsoup now requires core library desugaring so this indirection is no longer necessary.


## API details the checks rely on
- `Range#isTracked()` and `Range.Position#isTracked()` report whether source position tracking (`Parser#setTrackPosition(true)`) recorded that range or position; both are `false` for the untracked range and positions returned when tracking was off. `Parser#getMaxDepth()` and `Parser#setMaxDepth(int)` are the public accessor pair; the default depth is 512 for HTML and XML.
- Exact texts and contracts that our checks compare (they extend the entries above):
  - DOM cycles: an insertion or replacement that would create a cycle throws `ValidationException` with the message `Cannot add a node here because it would create a cycle.` and leaves the DOM unchanged.
  - `Elements#before(Node)`, `after(Node)`, `prepend(Node)` and `append(Node)` insert a clone of the given node at each matched element (as the HTML string variants insert freshly parsed nodes); the node passed in is never inserted itself and keeps its own parent (for a new node, `parent()` stays `null`).
  - `Node#outerHtml(Appendable)` is public, declared as `<T extends Appendable> T outerHtml(T appendable)`, and returns the supplied appendable, like `Element#html(T)`.
  - HTTP content types: an unsupported response content type throws `UnsupportedMimeTypeException` with the message `Unhandled content type. Must be a text or XML media type`.
  - Redirects: when a redirect would need to replay a streamed request body (a `requestBodyStream(...)` body, or multipart data with an `InputStream` file part, on 307/308 or on 301/302 for a non-POST method), execution throws an `IOException` whose message contains `streamed request body`. A redirect to an `http:` / `https:` location that resolves to a URL with no host (for example `https:/foo/bar`) fails with an `IOException` (a `MalformedURLException`) whose message contains `host is missing`.
  - `HttpClientExecutor` (the Java 11+ transport) caches the client shared by requests without per-request settings in a `private static volatile` field named `sharedClientState`; `null` means that no shared client has been created yet, and the next request creates one. Our tests reset this field to `null` by reflection after each test.
  - Selectors: `[abs:=...]`-style queries whose key is only `abs:` (for example `[abs:!=]`, `[ abs:^=]`) throw `Selector.SelectorParseException` with the message `Absolute attribute key must have a name`; a quoted key or value with no content (for example `["="]`) is rejected when the query is parsed, with the message `Quoted value must have content`. Internal attribute keys (such as the user-data key `/jsoup.userdata`) are never matched by attribute selectors. An empty value is accepted for `[attr=]`, `[attr='']`, `[attr^='']`, `[attr$='']` and `[attr*='']`; `=` with an empty value matches elements whose attribute value is empty, and `^=`, `$=` and `*=` with an empty value match every element that has the attribute.
  - Structural evaluator memos: `StructuralEvaluator.threadMemo` is a `ThreadLocal<Map<Node, Map<Node, Boolean>>>` (declared with the `Map` interface types). Memos stay in place during matching (direct `matches(...)` calls and `Collector.stream(...)` keep them) and are cleared by `Evaluator#reset()`, which cascades to the wrapped evaluators; `select(...)` resets the evaluator after collecting, so after a `select` the memos are empty.
  - Source ranges: `Range.AttributeRange#isTracked()` is public and reports whether the attribute range was recorded by a tracked parse (`false` when built from untracked ranges). A `Range.Position` created with a negative offset is untracked; a `Range` or `Range.Position` created by hand (not by a parse) takes its identity from the offsets only (`equals` / `hashCode` ignore the line and column passed in), and its line and column are derived from the offset on a single line (`new Range.Position(10, 3, 4)` reports line 1, column 11). `Attributes#sourceRange(String, AttributeRange)` on the attributes of an element from a tracked parse accepts only ranges recorded by that same parse; any other range (from another parse, or built by hand) throws `IllegalArgumentException` with the message `Source ranges must come from the same parse` and changes nothing. Ranges are bound to visible attributes: adding or removing internal keys, or removing another attribute, does not change the range of the remaining attributes, and a removed attribute's range becomes untracked.
  - Parser depth: the limit counts the `Document` itself, so with the default of 512 the deepest element has 512 ancestors including the document; deeper elements are added at that level.
  - XML: an unterminated `<!DOCTYPE ... [` internal subset consumes the rest of the input into the doctype and records one parse error, `Unexpectedly reached end of file (EOF) in input state [DoctypeInternalSubset]` (the tokeniser state is named `DoctypeInternalSubset`).
  - HTML: formatting elements that the parser re-creates (for example `<a 1>` re-opened inside following `<div>`s) copy valueless attributes as valueless, so they serialize as `<a 1></a>`, not `<a 1=""></a>`.
  - `CharacterReader#consumeLetterSequence()` consumes ASCII letters only (`"Oneã"` gives `"One"`).
  - `ControllableInputStream`: when it must refill its buffer while a mark is active, it keeps the bytes from the mark onward at the start of its fixed `SharedConstants.DefaultBufferSize` buffer and fills only the space that remains; a `read` that can be served partly from the current buffer returns only those bytes without refilling, and a `read` that needs a refill returns at most what that one fill added (with a mark set at offset 500 of the first full buffer: reading the rest of that buffer returns 7692 bytes, and the next read returns 500 bytes), and `reset()` still returns to the mark.

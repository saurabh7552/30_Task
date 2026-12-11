export default async function workflow(host) {
  const evidenceSchema = {
    type: "object",
    required: ["complete", "evidence", "unresolved"],
    properties: {
      complete: { type: "boolean" },
      evidence: { type: "array", items: { type: "string" } },
      unresolved: { type: "array", items: { type: "string" } }
    }
  };
  const areas = [
    "HTML parser core: open src/main/java/org/jsoup/parser/{Parser,HtmlTreeBuilder,HtmlTreeBuilderState,Tokeniser,TokeniserState,CharacterReader,Tag,TagSet,ParseSettings}.java and report current max-depth handling, scope/implied-end-tag checks, noscript handling, RCDATA/RAWTEXT/script parsing, template handling, foreign/SVG-MathML handling, formatting-element adoption, TagSet/Tag caching. Quote current code facts.",
    "Source ranges and streams: open src/main/java/org/jsoup/nodes/{Range,Attributes,Node,Element}.java plus src/main/java/org/jsoup/parser/{Parser,StreamParser}.java and src/main/java/org/jsoup/internal/{ControllableInputStream,SharedConstants}.java. Report current Range/Position/AttributeRange tracking, Attributes source-range storage, StreamParser selectFirst behavior, ControllableInputStream mark/reset refill logic.",
    "Selectors and traversal: open src/main/java/org/jsoup/select/{Selector,StructuralEvaluator,Collector,Elements,NodeTraversor}.java plus src/main/java/org/jsoup/helper/Regex.java and src/main/java/org/jsoup/nodes/Element.java classList/classNames/hasClass. Report current abs: key handling, quoted values, empty-value semantics, internal-key matching, threadMemo type and reset behavior, re2j error mapping, NodeTraversor head-edit rules, Elements Node-overload presence, classList presence.",
    "W3C and XML: open src/main/java/org/jsoup/helper/W3CDom.java, src/main/java/org/jsoup/parser/XmlTreeBuilder.java, src/main/java/org/jsoup/nodes/{Document,XmlDeclaration,Entities}.java. Report current namespace tracking, PI/comment/CDATA conversion, namespace-aware setting, invalid-name handling, doctype system-id quoting, supplementary-char escaping path.",
    "Connections and cleaning: open src/main/java/org/jsoup/{Connection.java,Jsoup.java}, src/main/java/org/jsoup/helper/{HttpConnection,DataUtil,UrlBuilder}.java, src/main/java11/org/jsoup/helper/HttpClientExecutor.java, src/main/java/org/jsoup/safety/{Cleaner,Safelist}.java, src/main/java/org/jsoup/internal/StringUtil.java. Report current redirect codes, streamed-body redirect behavior, shared HttpClient caching field, content-type matching, SOCKS handling, credential forwarding, URL normalization, multipart CR/LF handling, Cleaner absolute-URL and enforced-attribute behavior, nofollow check.",
    "Node DOM APIs: open src/main/java/org/jsoup/nodes/{Node,Element,Elements,Document}.java. Report current cycle checks on insert/replace, outerHtml(Appendable) presence, children-cache invalidation on replaceWith, text-boundary Tag options, br/dialog/search TagSet entries."
  ];
  const reports = await host.parallel(areas.map((input, i) => ({ input: input + " Return complete/evidence/unresolved.", schema: evidenceSchema, label: "research-" + i })));
  const synthesis = await host.agent({ input: "Synthesize these research reports into one implementation checklist grouped by file to change, preserving file paths, current-behavior facts, and gaps: " + reports.map(r => r.ref).join("\n"), schema: evidenceSchema, label: "synthesis" });
  return { reports, synthesis };
}
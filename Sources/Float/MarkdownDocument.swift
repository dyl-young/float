import AppKit
import FloatCore
import SwiftUI
import WebKit

/// Keep rich blocks in one document so WebKit can select across their boundaries.
struct MarkdownDocument: NSViewRepresentable {
    let blocks: [MarkdownBlock]
    let isUser: Bool
    let chips: [ComposerSkillChip]

    @Environment(\.colorScheme) private var colorScheme
    @State private var height: CGFloat = 20

    private static let dataStore = WKWebsiteDataStore.nonPersistent()

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MarkdownWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = Self.dataStore
        configuration.userContentController.add(context.coordinator, name: "markdown")
        let view = MarkdownWebView(frame: .zero, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.underPageBackgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.loadHTMLString(Self.page, baseURL: nil)
        return view
    }

    func updateNSView(_ view: MarkdownWebView, context: Context) {
        context.coordinator.height = $height
        context.coordinator.update(view, blocks: blocks, isUser: isUser, chips: chips, palette: palette)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MarkdownWebView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: height)
    }

    static func dismantleNSView(_ view: MarkdownWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "markdown")
        view.navigationDelegate = nil
    }

    private var palette: String {
        let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        var result = ""
        appearance?.performAsCurrentDrawingAppearance {
            let colors: [(String, NSColor)] = [
                ("text", Theme.textColor), ("muted", NSColor(Theme.muted)),
                ("accent", Theme.accentInkColor), ("chip", Theme.skillFillColor),
                ("code", NSColor(Theme.codeBlock)), ("border", NSColor(Theme.border)),
            ]
            result = colors.compactMap { name, color in
                guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
                return "--\(name):rgba(\(Int(rgb.redComponent * 255)),\(Int(rgb.greenComponent * 255)),\(Int(rgb.blueComponent * 255)),\(rgb.alphaComponent));"
            }.joined()
        }
        return result
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var height: Binding<CGFloat>?
        private var isReady = false
        private var blocks: [MarkdownBlock] = []
        private var chips: [ComposerSkillChip] = []
        private var isUser = false
        private var palette = ""

        func update(_ view: WKWebView, blocks: [MarkdownBlock], isUser: Bool,
                    chips: [ComposerSkillChip], palette: String) {
            guard self.blocks != blocks || self.chips != chips || self.isUser != isUser || self.palette != palette else { return }
            self.blocks = blocks
            self.chips = chips
            self.isUser = isUser
            self.palette = palette
            render(in: view)
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            isReady = true
            render(in: view)
        }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated, let url = action.request.url {
                NSWorkspace.shared.open(url)
            }
            return action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let value = message.body as? Double, value.isFinite, value >= 0 {
                let measured = CGFloat(max(1, ceil(value)))
                if height?.wrappedValue != measured { height?.wrappedValue = measured }
            } else if let code = message.body as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
            }
        }

        private func render(in view: WKWebView) {
            guard isReady else { return }
            let html = MarkdownHTML(isUser: isUser, chips: chips).render(blocks)
            view.callAsyncJavaScript("update(html, palette)", arguments: ["html": html, "palette": palette],
                                     in: nil, in: .page, completionHandler: nil)
        }
    }

    private static let page = """
    <!doctype html>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
    <style>
      html, body { margin: 0; overflow: hidden; background: transparent; }
      main { display: flow-root; font: 13.5px/19px -apple-system, sans-serif; color: var(--text); overflow-wrap: anywhere; }
      main :is(p, h1, h2, h3, h4, h5, h6, blockquote, ol, ul, hr, .code, .table) { margin: 0; }
      main :is(p, blockquote, ol, ul, hr, .code, .table):not(:first-child) { margin-top: 9.36px; }
      main :is(h1, h2, h3, h4, h5, h6):not(:first-child) { margin-top: 18px; }
      h1, h2, h3, h4, h5, h6 { font-size: 14px; font-weight: 600; }
      h4, h5, h6 { font-size: 12.6px; }
      h6 { color: var(--muted); }
      p, h1, h2, h3, h4, h5, h6, td { white-space: pre-wrap; }
      a { color: var(--accent); text-decoration: none; }
      a:hover { text-decoration: underline; }
      ul, ol { padding-inline-start: 22px; }
      ul ul { list-style-type: circle; }
      ul ul ul { list-style-type: square; }
      ol.alphabetic { list-style-type: lower-alpha; }
      ol.roman { list-style-type: lower-roman; }
      li + li { margin-top: 3.6px; }
      li > p:first-of-type { display: inline; }
      li.task { list-style: none; }
      .check { float: inline-start; margin-inline-start: -19px; }
      blockquote { border-inline-start: 1.8px solid var(--muted); padding-inline-start: 11.52px; }
      hr { border: 0; border-top: 1px solid var(--muted); }
      code, pre { font-family: ui-monospace, monospace; }
      :not(pre) > code { font-size: 85%; background: color-mix(in srgb, var(--text) 10%, transparent); }
      .code { border-radius: 8px; background: var(--code); }
      .toolbar { display: flex; height: 26px; align-items: center; gap: 6px; padding: 0 6px 0 10px;
                 font: 10.5px ui-monospace, monospace; color: var(--muted); -webkit-user-select: none; }
      .toolbar img { width: 13px; height: 13px; }
      .toolbar button:first-of-type { margin-inline-start: auto; }
      .toolbar button { border: 0; border-radius: 4px; background: transparent; color: inherit; width: 20px; height: 20px;
                        padding: 3px; display: grid; place-items: center; }
      .toolbar button:hover { color: var(--text); background: color-mix(in srgb, var(--text) 10%, transparent); }
      .toolbar svg { width: 14px; height: 14px; stroke: currentColor; fill: none; }
      pre { margin: 0; padding: 2px 12px 10px; font-size: 12px; line-height: 17px; white-space: pre-wrap; }
      pre.unwrapped { white-space: pre; overflow-x: auto; }
      .table { overflow-x: auto; }
      table { border-collapse: collapse; min-width: 100%; width: max-content; font-size: 12.6px; }
      th, td { max-width: 345.6px; padding: 6.48px 10.8px; vertical-align: top; text-align: start;
               border-bottom: 1px solid var(--border); }
      th { padding-block: 7.92px; font-weight: 600; }
      tr > :first-child { padding-inline-start: 0; }
      tr > :last-child { padding-inline-end: 0; }
      .chip { display: inline-block; max-width: min(280px, 100%); overflow: hidden; text-overflow: ellipsis;
              white-space: nowrap; vertical-align: -4px; padding: 0 7px; border-radius: 6px;
              background: var(--chip); color: var(--accent); font: 500 12px/20px -apple-system, sans-serif; }
      .chip svg { width: 11px; height: 11px; vertical-align: -1px; margin-inline-end: 4px;
                  fill: none; stroke: currentColor; stroke-linejoin: round; }
    </style>
    <main></main>
    <script>
      const main = document.querySelector('main');
      const bridge = window.webkit.messageHandlers.markdown;
      new ResizeObserver(() => bridge.postMessage(main.getBoundingClientRect().height)).observe(main);
      let previous = [];
      function update(html, palette) {
        main.style.cssText = palette;
        const template = document.createElement('template');
        template.innerHTML = html;
        const incoming = Array.from(template.content.children);
        const signatures = incoming.map(node => node.outerHTML);
        // Retain the existing prefix during streaming, including any selection or code wrap state.
        let index = 0;
        while (index < previous.length && previous[index] === signatures[index]) index++;
        while (main.children.length > index) main.lastElementChild.remove();
        main.append(...incoming.slice(index));
        previous = signatures;
      }
      main.addEventListener('click', event => {
        const button = event.target.closest('button');
        if (!button) return;
        const pre = button.closest('.code').querySelector('pre');
        if (button.dataset.action === 'wrap') {
          const unwrapped = pre.classList.toggle('unwrapped');
          button.setAttribute('aria-pressed', String(unwrapped));
          button.title = unwrapped ? 'Wrap lines' : 'Disable line wrap';
          button.setAttribute('aria-label', button.title);
        } else {
          bridge.postMessage(pre.textContent);
          button.title = 'Copied';
          button.setAttribute('aria-label', 'Copied');
          button.querySelector('path').setAttribute('d', 'M3 7l3 3 5-6');
          clearTimeout(button.copyTimer);
          button.copyTimer = setTimeout(() => {
            button.title = 'Copy code';
            button.setAttribute('aria-label', 'Copy code');
            button.querySelector('path').setAttribute('d', button.dataset.path);
          }, 1500);
        }
      });
    </script>
    """
}

final class MarkdownWebView: WKWebView {
    static func focused(in window: NSWindow) -> MarkdownWebView? {
        var view = window.firstResponder as? NSView
        while let current = view {
            if let markdown = current as? MarkdownWebView { return markdown }
            view = current.superview
        }
        return nil
    }

    func copySelection() {
        evaluateJavaScript("window.getSelection().toString()") { value, _ in
            guard let text = value as? String, !text.isEmpty else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if let window, Self.focused(in: window) !== self { window.makeFirstResponder(self) }
        super.mouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
            super.scrollWheel(with: event)
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }
}

private struct MarkdownHTML {
    let isUser: Bool
    let chips: [ComposerSkillChip]

    func render(_ blocks: [MarkdownBlock], orderedDepth: Int = 0) -> String {
        blocks.map { block in
            switch block {
            case .paragraph(let spans):
                "<p>\(inline(spans))</p>"
            case .heading(let level, let spans):
                "<h\(level)>\(inline(spans))</h\(level)>"
            case .quote(let children):
                "<blockquote>\(render(children, orderedDepth: orderedDepth))</blockquote>"
            case .rule:
                "<hr>"
            case .list(let start, let items):
                list(start: start, items: items, orderedDepth: orderedDepth)
            case .table(let table):
                renderTable(table)
            case .code(let language, let text):
                code(language: language, text: text)
            }
        }.joined()
    }

    private func list(start: UInt?, items: [MarkdownListItem], orderedDepth: Int) -> String {
        let tag = start == nil ? "ul" : "ol"
        let style = isUser || orderedDepth == 0 ? "" : orderedDepth == 1 ? "alphabetic" : "roman"
        let attributes = start.map { " start=\"\($0)\" class=\"\(style)\"" } ?? ""
        let children = items.map { item in
            let body = render(item.blocks, orderedDepth: orderedDepth + (start == nil ? 0 : 1))
            if let checked = item.checked {
                let mark = checked ? "☑" : "☐"
                let label = checked ? "Checked" : "Unchecked"
                return "<li class=\"task\"><span class=\"check\" role=\"img\" aria-label=\"\(label)\">\(mark)</span>\(body)</li>"
            }
            return "<li>\(body)</li>"
        }.joined()
        return "<\(tag)\(attributes)>\(children)</\(tag)>"
    }

    private func renderTable(_ table: MarkdownTable) -> String {
        let rows = table.rows.enumerated().map { index, row in
            let tag = index == 0 ? "th" : "td"
            let cells = table.alignments.enumerated().map { column, alignment in
                let align = alignment == .center ? "center" : alignment == .trailing ? "end" : "start"
                let body = row.indices.contains(column) ? inline(row[column]) : ""
                return "<\(tag) style=\"text-align:\(align)\">\(body)</\(tag)>"
            }.joined()
            return "<tr>\(cells)</tr>"
        }.joined()
        return "<div class=\"table\"><table>\(rows)</table></div>"
    }

    private func code(language: String?, text: String) -> String {
        let label = language.map(escape) ?? ""
        let icon = language.flatMap(languageIcon)
        let title = icon.map { "<img src=\"\($0)\" alt=\"\(label)\" title=\"\(label)\">" } ?? label
        let wrap = toolbarButton(action: "wrap", label: "Disable line wrap", path: "M2 3h10M2 6h8a2 2 0 0 1 0 4H6m2-2-2 2 2 2M2 9h2",
                                 attributes: " aria-pressed=\"false\"")
        let copy = toolbarButton(action: "copy", label: "Copy code", path: "M5 4h7v8H5zM9 4V2H2v8h3")
        return "<div class=\"code\"><div class=\"toolbar\">\(title)\(wrap)\(copy)</div><pre><code>\(escape(text))</code></pre></div>"
    }

    private func toolbarButton(action: String, label: String, path: String, attributes: String = "") -> String {
        """
        <button data-action="\(action)" data-path="\(path)" title="\(label)" aria-label="\(label)"\(attributes)>
        <svg viewBox="0 0 14 14" aria-hidden="true"><path d="\(path)"/></svg></button>
        """
    }

    private func languageIcon(_ language: String) -> String? {
        let asset: String
        switch language.lowercased() {
        case "swift", "html", "css", "json", "go": asset = language.lowercased()
        case "python", "py": asset = "python"
        case "javascript", "js", "jsx", "mjs", "cjs": asset = "javascript"
        case "typescript", "ts", "tsx", "mts", "cts": asset = "typescript"
        case "shell", "shellscript", "bash", "sh", "zsh", "fish": asset = "shell"
        case "markdown", "md", "mdx": asset = "markdown"
        case "yaml", "yml": asset = "yaml"
        case "rust", "rs": asset = "rust"
        default: return nil
        }
        guard let url = Bundle.main.url(forResource: asset, withExtension: "svg", subdirectory: "languages"),
              let data = try? Data(contentsOf: url) else { return nil }
        return "data:image/svg+xml;base64," + data.base64EncodedString()
    }

    private func inline(_ spans: [MarkdownSpan]) -> String {
        spans.map { span in
            var value = escape(span.text)
            if !chips.isEmpty, !span.code, span.link == nil {
                var start = span.text.startIndex
                value = ""
                for (range, chip) in ComposerSkillChip.matches(in: span.text, chips: chips) {
                    value += escape(String(span.text[start..<range.lowerBound]))
                    value += """
                    <span class="chip"><svg viewBox="0 0 12 12" aria-hidden="true"><path d="M7 1 2 7h4l-1 4 5-6H6z"/></svg>\(escape(chip.label))</span>
                    """
                    start = range.upperBound
                }
                value += escape(String(span.text[start...]))
            }
            if span.code { value = "<code>\(value)</code>" }
            if span.bold { value = "<strong>\(value)</strong>" }
            if span.italic { value = "<em>\(value)</em>" }
            if span.struck { value = "<s>\(value)</s>" }
            if let link = span.link, let scheme = link.scheme?.lowercased(),
               !["javascript", "data", "vbscript"].contains(scheme) {
                value = "<a href=\"\(escape(link.absoluteString))\">\(value)</a>"
            }
            return value
        }.joined()
    }

    private func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

import AppKit
import FloatCore
import SwiftUI

struct MessageMarkdown: View {
    let source: String
    var isUser = false
    var chips: [ComposerSkillChip] = []

    @State private var lastBlocks: [MarkdownBlock] = []

    var body: some View {
        let isLong = source.utf8.count > 24_000
        let blocks = isLong ? lastBlocks : Self.cache.blocks(source, isUser: isUser)
        Group {
            if chips.isEmpty, blocks.count == 1, case .paragraph(let spans) = blocks[0] {
                MarkdownText(spans: spans)
            } else if !blocks.isEmpty {
                MarkdownDocument(blocks: blocks, isUser: isUser, chips: chips)
            }
        }
            .tint(Theme.accentInk)
            .task(id: source) {
                if isLong {
                    let source = source
                    let isUser = isUser
                    let blocks = await Task.detached(priority: .userInitiated) {
                        Self.cache.blocks(source, isUser: isUser)
                    }.value
                    guard !Task.isCancelled else { return }
                    lastBlocks = blocks
                } else if source.utf8.count > 20_000 {
                    lastBlocks = blocks
                }
            }
    }

    nonisolated private static let cache = MarkdownCache()
}

// NSCache supports concurrent reads and writes. Values are immutable, so the
// timeline and the frosted composer can share them across background parses.
private final class MarkdownCache: @unchecked Sendable {
    private final class Parsed {
        let blocks: [MarkdownBlock]
        init(_ blocks: [MarkdownBlock]) { self.blocks = blocks }
    }

    private let cache = NSCache<NSString, Parsed>()

    init() {
        cache.countLimit = 128
        cache.totalCostLimit = 1_000_000
    }

    func blocks(_ source: String, isUser: Bool) -> [MarkdownBlock] {
        let key = (isUser ? "+" + source : "-" + source) as NSString
        if let parsed = cache.object(forKey: key) { return parsed.blocks }
        let blocks = ChatMarkdown.parse(source, preserveLineBreaks: isUser)
        cache.setObject(Parsed(blocks), forKey: key, cost: key.length)
        return blocks
    }
}

private struct MarkdownText: View {
    let spans: [MarkdownSpan]
    private let size: CGFloat = 13.5

    var body: some View {
        Text(spans.reduce(into: AttributedString()) { text, span in
            text += styled(span.text, like: span)
        })
        .foregroundStyle(Theme.text)
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }

    private func styled(_ value: String, like span: MarkdownSpan) -> AttributedString {
        var run = AttributedString(value)
        let font = span.code
            ? Font.system(size: max(10.5, size * 0.85), design: .monospaced)
            : Font.system(size: size)
        var styled = span.bold ? font.bold() : font
        if span.italic { styled = styled.italic() }
        run.font = styled
        if span.code { run.backgroundColor = Theme.text.opacity(0.10) }
        if span.struck { run.strikethroughStyle = .single }
        if let link = span.link {
            run.link = link
            run.foregroundColor = Theme.accentInk
        }
        return run
    }
}

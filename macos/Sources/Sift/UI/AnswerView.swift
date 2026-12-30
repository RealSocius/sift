import SwiftUI

/// The questions and answers of a conversation, in place of the search results.
struct AnswerView: View {
    let model: AnswerModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(model.turns) { turn in
                        TurnView(turn: turn, isAnswering: model.isAnswering && turn.id == model.turns.last?.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PanelLayout.contentInset)
                .padding(.vertical, 12)
            }
            .fadingBottomEdge()
            // The new question goes to the top, with room for its answer below.
            .onChange(of: model.turns.count) {
                if let last = model.turns.last { proxy.scrollTo(last.id, anchor: .top) }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct TurnView: View {
    let turn: AnswerTurn
    let isAnswering: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(turn.question)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            if turn.answer.isEmpty, isAnswering {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Waiting for the answer")
            }
            ForEach(Array(AnswerBlock.blocks(in: turn.answer).enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let text): Text(text).lineSpacing(4)
                case .code(let code):
                    Text(code)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            if let error = turn.error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        }
        .font(.system(size: 15))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A part of an answer. SwiftUI only formats Markdown within a line.
enum AnswerBlock: Equatable {
    case text(AttributedString)
    case code(String)

    /// Also works while the answer is still arriving, so a code block may not be closed yet.
    static func blocks(in answer: String) -> [AnswerBlock] {
        var blocks: [AnswerBlock] = []
        var lines: [String] = []
        var isCode = false
        func endBlock() {
            let block = lines.joined(separator: "\n").trimmingCharacters(in: isCode ? .newlines : .whitespacesAndNewlines)
            if !block.isEmpty { blocks.append(isCode ? .code(block) : .text(formatted(block))) }
            lines = []
        }
        for line in answer.components(separatedBy: "\n") {
            if line.drop(while: \.isWhitespace).hasPrefix("```") {
                endBlock()
                isCode.toggle()
            } else {
                lines.append(isCode ? line : bulleted(line))
            }
        }
        endBlock()
        return blocks
    }

    private static func bulleted(_ line: String) -> String {
        let indent = line.prefix(while: \.isWhitespace)
        let rest = line.dropFirst(indent.count)
        return rest.hasPrefix("- ") || rest.hasPrefix("* ") ? indent + "•  " + rest.dropFirst(2) : line
    }

    private static func formatted(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

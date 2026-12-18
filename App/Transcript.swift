import SwiftUI

struct Transcript: View {
    let chat: Conversation
    let retry: () -> Void
    @State private var follow = true

    var body: some View {
        let turns = chat.ordered
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    ForEach(turns) { turn in
                        TurnView(turn: turn, isLast: turns.last?.id == turn.id, retry: retry)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.top, for: .alignment)
            .scrollDismissesKeyboard(.interactively)
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting { follow = false }
                if phase == .idle {
                    let g = context.geometry
                    follow = g.contentSize.height - g.visibleRect.maxY < 60
                }
            }
            .onChange(of: turns.last?.id) {
                follow = true
                reader.scrollTo("bottom", anchor: .bottom)
            }
            .onChange(of: turns.last?.answer) {
                if follow { reader.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: turns.last?.status) {
                if follow { reader.scrollTo("bottom", anchor: .bottom) }
            }
            .overlay(alignment: .bottom) {
                if !follow {
                    Button {
                        follow = true
                        reader.scrollTo("bottom", anchor: .bottom)
                    } label: {
                        Image(systemName: "arrow.down").frame(width: 44, height: 44)
                            .background(.regularMaterial, in: Circle()).shadow(radius: 3)
                    }
                    .accessibilityLabel("К последнему сообщению")
                    .padding(.bottom, 10)
                }
            }
        }
    }
}

enum AnswerText {
    static func display(_ source: String, streaming: Bool) -> AttributedString {
        // Avoid reparsing every token or flattening multiline code and link destinations.
        guard !streaming, !source.contains("```"), !source.contains("]("),
              let formatted = try? AttributedString(
                markdown: source,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
              ), !formatted.runs.contains(where: { $0.link != nil || $0.imageURL != nil })
        else { return AttributedString(source) }
        return formatted
    }
}

private struct TurnView: View {
    let turn: Turn
    let isLast: Bool
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(turn.question)
                .textSelection(.enabled)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(.indigo.opacity(0.13), in: RoundedRectangle(cornerRadius: 21))
                .padding(.leading, 32)
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(spacing: 6) {
                Image(systemName: "sparkle").foregroundStyle(.indigo)
                Text("Элена").font(.subheadline.bold())
                if turn.status == "pending" {
                    ProgressView().controlSize(.small)
                    if turn.answer.isEmpty {
                        Text("Думаю…").foregroundStyle(.secondary).font(.subheadline)
                    }
                }
            }
            if !turn.answer.isEmpty {
                Text(AnswerText.display(turn.answer, streaming: turn.status == "pending"))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if turn.error != nil || turn.status == "stopped" {
                VStack(alignment: .leading, spacing: 8) {
                    Text(turn.error?.description ?? "Ответ остановлен")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                    if isLast {
                        Button("Повторить", systemImage: "arrow.clockwise", action: retry)
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("retry")
                    }
                }
            }
        }
    }
}

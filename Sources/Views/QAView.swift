import SwiftUI

struct QAMessage: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var text: String
    var citations: [QACitation] = []
    var suggestedTitle: String?
    var originChatName: String?
}

/// Clean WeChat-inspired Q&A panel over locally cached messages, summaries & inspirations.
struct QAPanelView: View {
    let scope: QAScope
    let onSaveInspiration: (InspirationCard) -> Void

    @EnvironmentObject var model: AppModel
    @State private var messages: [QAMessage] = []
    @State private var input = ""
    @State private var asking = false
    @State private var errorText: String?
    @State private var savedCardIDs: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty { emptyHint }
                        ForEach(messages) { msg in
                            bubble(msg).id(msg.id)
                        }
                        if asking {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("正在检索本地缓存并请求 \(LLMConfigStore.activeProfile.name)…")
                                    .font(.caption)
                                    .foregroundStyle(WQTheme.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .rexCard(padding: 12, cornerRadius: 14)
                        }
                        if let errorText {
                            Text(errorText)
                                .font(.caption)
                                .foregroundStyle(WQTheme.coral)
                                .rexCard(padding: 12, cornerRadius: 14)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            inputBar
        }
    }

    private var emptyHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(hintTitle)
                .font(.subheadline.weight(.semibold))
            Text(hintBody)
                .font(.caption)
                .foregroundStyle(WQTheme.textSecondary)
                .lineSpacing(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rexCard(padding: 16, cornerRadius: 16)
    }

    private var hintTitle: String {
        switch scope {
        case .global: return "问全部已缓存会话"
        case .chat(let c): return "问「\(c.name)」"
        }
    }

    private var hintBody: String {
        switch scope {
        case .global:
            return "基于本地已缓存的聊天记录、历史日报和灵感笔记回答，例如「上周谁提到了可转债？」「群里推荐过哪些 AI 工具？」。"
        case .chat:
            return "仅在该会话已缓存的记录和历史日报内检索回答。"
        }
    }

    private var placeholder: String {
        switch scope {
        case .global: return "基于本地缓存提问…"
        case .chat: return "追问本群内容…"
        }
    }

    @ViewBuilder
    private func bubble(_ msg: QAMessage) -> some View {
        switch msg.role {
        case .user:
            HStack {
                Spacer(minLength: 44)
                Text(msg.text)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(WQTheme.accent)
                    .foregroundStyle(WQTheme.onAccent)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                Text(msg.text)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineSpacing(4)
                    .textSelection(.enabled)

                if !msg.citations.isEmpty {
                    let citeLine = msg.citations.prefix(4).map { "\($0.chatName)·\($0.sender)" }.joined(separator: "  ")
                    Text("引用：\(citeLine)")
                        .font(.caption2)
                        .foregroundStyle(WQTheme.textSecondary)
                        .lineLimit(2)
                }

                if let title = msg.suggestedTitle, !title.isEmpty {
                    let saved = savedCardIDs.contains(msg.id)
                    HairlineDivider()
                    Button {
                        saveAsInspiration(msg, title: title)
                    } label: {
                        Label(saved ? "已存为灵感笔记" : "存为灵感笔记",
                              systemImage: saved ? "checkmark.circle.fill" : "plus.circle")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(saved ? WQTheme.textSecondary : WQTheme.accent)
                    .disabled(saved)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rexCard(padding: 14, cornerRadius: 14)
        }
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField(placeholder, text: $input, axis: .vertical)
                .font(.subheadline)
                .lineLimit(1...3)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(WQTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(WQTheme.hairline, lineWidth: 0.6))

            Button {
                Task { await ask() }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 34, height: 34)
                    .background(canAsk ? WQTheme.accent : WQTheme.surfaceMuted)
                    .foregroundStyle(canAsk ? WQTheme.onAccent : WQTheme.textSecondary)
                    .clipShape(Circle())
            }
            .disabled(!canAsk)
        }
        .padding(.vertical, 8)
    }

    private var canAsk: Bool {
        !asking && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func ask() async {
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        input = ""
        errorText = nil
        messages.append(QAMessage(role: .user, text: question))
        asking = true
        defer { asking = false }
        do {
            let client = try DeepSeekClient.fromSettings()
            let answer = try await QAEngine.ask(question: question, scope: scope, chats: model.chats, client: client)
            let originName: String?
            if case .chat(let chat) = scope {
                originName = chat.name
            } else {
                originName = answer.citations.first?.chatName
            }
            messages.append(QAMessage(
                role: .assistant,
                text: answer.text,
                citations: answer.citations,
                suggestedTitle: answer.suggestedTitle,
                originChatName: originName
            ))
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func saveAsInspiration(_ msg: QAMessage, title: String) {
        let card = InspirationCard(
            id: UUID().uuidString,
            chatID: "qa",
            chatName: msg.originChatName ?? "AI 问答",
            title: title,
            content: msg.text,
            category: "AI 问答",
            tags: ["AI问答"],
            sourceURL: nil,
            sourceSender: "AI 提问",
            sourceQuote: msg.citations.first?.quote ?? "",
            starred: false,
            msgTime: Date(),
            createdAt: Date()
        )
        onSaveInspiration(card)
        savedCardIDs.insert(msg.id)
    }
}

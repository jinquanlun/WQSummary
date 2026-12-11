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

/// Chat-style Q&A over locally cached WeChat data (cleaned messages, summaries, inspiration
/// cards) via DeepSeek. `scope` narrows retrieval to one chat ("问本群") or searches everything
/// that has ever been cached. Nothing here touches WeChat's live container directly.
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
                                Text("正在检索本地缓存并请求 \(LLMConfigStore.activeProfile.name)…").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .rexCard(padding: 11)
                        }
                        if let errorText {
                            Text(errorText).font(.caption).foregroundStyle(WQTheme.coral).rexCard(padding: 11)
                        }
                    }
                    .padding(.vertical, 4)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(WQTheme.violet)
                Text(hintTitle).font(.subheadline.weight(.bold))
            }
            Text(hintBody).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rexCard()
    }

    private var hintTitle: String {
        switch scope {
        case .global: return "问全部会话"
        case .chat(let c): return "问「\(c.name)」"
        }
    }

    private var hintBody: String {
        switch scope {
        case .global:
            return "基于本地已缓存的聊天记录、历史总结和灵感卡片回答，例如「上周谁提到了可转债？」「最近群里推荐过哪些 AI 工具？」。只检索缓存过的内容，没缓存到的消息问不到。"
        case .chat:
            return "只在这个会话自己的聊天记录和历史总结里查找，不会混入其它群的信息。"
        }
    }

    private var placeholder: String {
        switch scope {
        case .global: return "问点什么…（基于本地缓存）"
        case .chat: return "追问这个群…"
        }
    }

    @ViewBuilder
    private func bubble(_ msg: QAMessage) -> some View {
        switch msg.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(msg.text)
                    .font(.subheadline)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(WQTheme.accent)
                    .foregroundStyle(WQTheme.onAccent)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 8) {
                Text(msg.text)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)

                if !msg.citations.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(msg.citations) { c in
                                RexBadge(text: "\(c.chatName) · \(c.sender)", icon: "quote.bubble", color: .secondary)
                            }
                        }
                    }
                }

                if let title = msg.suggestedTitle, !title.isEmpty {
                    let saved = savedCardIDs.contains(msg.id)
                    Button {
                        saveAsInspiration(msg, title: title)
                    } label: {
                        Label(saved ? "已存为灵感卡片" : "存为灵感卡片",
                              systemImage: saved ? "checkmark.circle.fill" : "ticket.fill")
                            .font(.caption.weight(.bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(saved ? WQTheme.emerald : WQTheme.violet)
                    .disabled(saved)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rexCard(padding: 13)
        }
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField(placeholder, text: $input, axis: .vertical)
                .lineLimit(1...3)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Button {
                Task { await ask() }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(canAsk ? WQTheme.accentBlue : Color.secondary.opacity(0.35))
            }
            .disabled(!canAsk)
        }
        .padding(.top, 8)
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

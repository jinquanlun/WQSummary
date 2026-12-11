import SwiftUI

enum InspirationsMode: String, CaseIterable {
    case cards = "灵感卡片"
    case qa = "AI 提问"
}

struct InspirationsView: View {
    @EnvironmentObject var model: AppModel
    @State private var mode: InspirationsMode = .cards
    @State private var searchText = ""
    @State private var selectedCategory = "全部"
    @State private var starredOnly = false
    @State private var editingCard: InspirationCard?
    @State private var showingNewNote = false
    @State private var toastText: String?

    private var categories: [String] {
        let existing = Set(model.inspirations.map(\.category))
        let configured = Pipelines.inspirationCategories()
        let merged = configured + existing.filter { !configured.contains($0) }.sorted()
        return ["全部"] + merged
    }

    private var filteredCards: [InspirationCard] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.inspirations.filter { card in
            if starredOnly && !card.starred { return false }
            if selectedCategory != "全部" && card.category != selectedCategory { return false }
            if q.isEmpty { return true }
            return card.title.localizedCaseInsensitiveContains(q)
                || card.content.localizedCaseInsensitiveContains(q)
                || card.chatName.localizedCaseInsensitiveContains(q)
                || card.tags.contains(where: { $0.localizedCaseInsensitiveContains(q) })
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RexBackdrop()

                VStack(spacing: 0) {
                    modeSwitchRow
                        .padding(.horizontal, 15)
                        .padding(.top, 8)

                    if mode == .cards {
                        cardsScrollView
                    } else {
                        QAPanelView(scope: .global, onSaveInspiration: { model.saveInspiration($0) })
                            .padding(.horizontal, 15)
                            .padding(.top, 10)
                    }
                }
            }
            .navigationTitle("灵感票夹")
            .searchable(text: $searchText, prompt: "搜索观点、链接或标签")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if mode == .cards {
                        Button {
                            starredOnly.toggle()
                        } label: {
                            Image(systemName: starredOnly ? "star.fill" : "star")
                                .foregroundStyle(starredOnly ? WQTheme.amber : .primary)
                        }
                        Button {
                            showingNewNote = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                        }
                    }
                }
            }
            .sheet(isPresented: $showingNewNote) {
                InspirationEditorSheet(card: nil, categories: Pipelines.inspirationCategories()) { card in
                    model.saveInspiration(card)
                }
            }
            .sheet(item: $editingCard) { card in
                InspirationEditorSheet(card: card, categories: Pipelines.inspirationCategories()) { updated in
                    model.saveInspiration(updated)
                }
            }
        }
        .onAppear { model.reloadDerivedData() }
    }

    private var modeSwitchRow: some View {
        HStack(spacing: 8) {
            ForEach(InspirationsMode.allCases, id: \.self) { m in
                let active = (mode == m)
                Button {
                    withAnimation(.snappy(duration: 0.18)) { mode = m }
                } label: {
                    Text(m.rawValue)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(active ? WQTheme.accent : WQTheme.surfaceMuted)
                        .foregroundStyle(active ? WQTheme.onAccent : .primary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private var cardsScrollView: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                categoryBar

                if let toastText {
                    Text(toastText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WQTheme.emerald)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .rexCard(padding: 11)
                }

                if filteredCards.isEmpty {
                    emptyState
                } else {
                    ForEach(filteredCards) { card in
                        RexTicketInspirationCard(
                            card: card,
                            onToggleStar: { model.toggleInspirationStar(card) },
                            onEdit: { editingCard = card },
                            onCopy: {
                                UIPasteboard.general.string = Self.formatMarkdown(card)
                                toastText = "已复制「\(card.title)」"
                            },
                            onDelete: { model.deleteInspiration(card) }
                        )
                    }
                }
            }
            .padding(.horizontal, 15)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { cat in
                    let active = (selectedCategory == cat)
                    Button {
                        withAnimation(.snappy(duration: 0.18)) { selectedCategory = cat }
                    } label: {
                        Text(cat)
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(active ? WQTheme.accent : WQTheme.surfaceMuted)
                            .foregroundStyle(active ? WQTheme.onAccent : .primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "ticket.fill")
                .font(.system(size: 36))
                .foregroundStyle(WQTheme.violet)
            Text("一张票，收好有价值的灵感")
                .font(.headline)
            Text("在「会话」页一键分析时，群里的精彩洞见、技术方案和分享文章会变成票根收藏在这里；也可以点右上角 + 手动新建。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .rexCard()
    }

    private static func formatMarkdown(_ c: InspirationCard) -> String {
        var lines = ["### \(c.title)", "", c.content]
        if !c.tags.isEmpty { lines.append("\n标签：" + c.tags.map { "#\($0)" }.joined(separator: " ")) }
        if let u = c.sourceURL { lines.append("链接：\(u)") }
        lines.append("来源：\(c.chatName)")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Rex Ticket Stub Inspiration Card (Inspired by Rex Screenshot 3)

private struct RexTicketInspirationCard: View {
    let card: InspirationCard
    let onToggleStar: () -> Void
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                RexBadge(text: card.category, icon: "sparkles", color: WQTheme.violet)
                RexBadge(text: card.chatName, color: .secondary)
                Spacer()
                Button(action: onEdit) {
                    Image(systemName: "pencil.line")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Button(action: onToggleStar) {
                    Image(systemName: card.starred ? "star.fill" : "star")
                        .foregroundStyle(card.starred ? WQTheme.amber : Color.secondary.opacity(0.45))
                }
                .buttonStyle(.plain)
            }

            Text(card.title)
                .font(.system(.headline, design: .rounded).weight(.bold))

            Text(card.content)
                .font(.subheadline)
                .foregroundStyle(.primary.opacity(0.92))
                .lineSpacing(3.5)
                .textSelection(.enabled)

            if let urlStr = card.sourceURL, let url = URL(string: urlStr) {
                Link(destination: url) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.right.square.fill")
                            .foregroundStyle(WQTheme.teal)
                        Text(urlStr)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(WQTheme.teal.opacity(0.11))
                    .foregroundStyle(WQTheme.teal)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if !card.sourceQuote.isEmpty {
                DisclosureGroup("原话摘录（\(card.sourceSender.isEmpty ? "群友" : card.sourceSender)）") {
                    HStack(alignment: .top, spacing: 8) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(WQTheme.amber)
                            .frame(width: 3)
                        Text(card.sourceQuote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .padding(.top, 4)
                }
                .font(.caption)
                .tint(.secondary)
            }

            // Rex Ticket Stub Perforated Divider
            RexTicketDivider()

            HStack(spacing: 8) {
                if !card.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(card.tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(WQTheme.violet)
                            }
                        }
                    }
                } else {
                    Text(Self.dateFmt.string(from: card.msgTime ?? card.createdAt))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(action: onCopy) {
                    Label("复制", systemImage: "doc.on.doc")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(WQTheme.accent)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .rexCard(padding: 15, cornerRadius: 22)
        .contextMenu {
            Button("编辑标题与内容 ✎", systemImage: "pencil", action: onEdit)
            Button("复制 Markdown", systemImage: "doc.on.doc", action: onCopy)
            Button(card.starred ? "取消收藏" : "收藏票根", systemImage: "star", action: onToggleStar)
            Button("删除", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}

private struct InspirationEditorSheet: View {
    let existing: InspirationCard?
    let categories: [String]
    let onSave: (InspirationCard) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var content: String
    @State private var category: String
    @State private var tagsText: String
    @State private var urlText: String

    init(card: InspirationCard?, categories: [String], onSave: @escaping (InspirationCard) -> Void) {
        self.existing = card
        self.categories = categories
        self.onSave = onSave
        _title = State(initialValue: card?.title ?? "")
        _content = State(initialValue: card?.content ?? "")
        _category = State(initialValue: card?.category ?? categories.first ?? "随想")
        _tagsText = State(initialValue: card?.tags.joined(separator: ", ") ?? "")
        _urlText = State(initialValue: card?.sourceURL ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("卡片标题（可自定义）", text: $title)
                TextField("核心想法 / 笔记", text: $content, axis: .vertical)
                    .lineLimit(4...9)
                Picker("分类", selection: $category) {
                    ForEach(Array(Set(categories + [category])).sorted(), id: \.self) { Text($0).tag($0) }
                }
                TextField("标签（逗号分隔）", text: $tagsText)
                TextField("相关链接（http... 可选）", text: $urlText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .navigationTitle(existing == nil ? "记录灵感" : "编辑灵感")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                        let u = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let card = InspirationCard(
                            id: existing?.id ?? UUID().uuidString,
                            chatID: existing?.chatID ?? "manual",
                            chatName: existing?.chatName ?? "手动记录",
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            content: content.trimmingCharacters(in: .whitespacesAndNewlines),
                            category: category,
                            tags: tags,
                            sourceURL: u.hasPrefix("http") ? u : nil,
                            sourceSender: existing?.sourceSender ?? "我",
                            sourceQuote: existing?.sourceQuote ?? "",
                            starred: existing?.starred ?? false,
                            msgTime: existing?.msgTime ?? Date(),
                            createdAt: existing?.createdAt ?? Date()
                        )
                        onSave(card)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

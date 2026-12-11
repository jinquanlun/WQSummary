import SwiftUI

enum SummariesMode: String, CaseIterable {
    case digest = "深度总结"
    case billing = "转账与红包"
}

struct SummariesView: View {
    @EnvironmentObject var model: AppModel
    @State private var mode: SummariesMode = .digest
    @State private var searchText = ""
    @State private var selectedChatFilter = "全部"
    @State private var activeRecord: SummaryRecord?

    private var chatFilterOptions: [String] {
        var seen: Set<String> = []
        var names: [String] = []
        for r in model.summaries {
            if seen.insert(r.chatName).inserted { names.append(r.chatName) }
        }
        return ["全部"] + names
    }

    private var filteredRecords: [SummaryRecord] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.summaries.filter { rec in
            if selectedChatFilter != "全部" && rec.chatName != selectedChatFilter { return false }
            if q.isEmpty { return true }
            return rec.chatName.localizedCaseInsensitiveContains(q)
                || rec.markdown.localizedCaseInsensitiveContains(q)
                || (rec.digest?.headline.localizedCaseInsensitiveContains(q) ?? false)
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

                    if mode == .digest {
                        digestScrollView
                    } else {
                        BillingPanelView()
                            .padding(.top, 8)
                    }
                }
            }
            .navigationTitle(mode == .digest ? "群聊日报" : "转账与红包")
            .searchable(text: $searchText, prompt: "搜索会话名、议题、资源或结论")
            .sheet(item: $activeRecord) { rec in
                SummaryDetailSheet(record: rec)
            }
        }
        .onAppear { model.reloadDerivedData() }
    }

    private var modeSwitchRow: some View {
        HStack(spacing: 8) {
            ForEach(SummariesMode.allCases, id: \.self) { m in
                let active = (mode == m)
                Button {
                    withAnimation(.snappy(duration: 0.18)) { mode = m }
                } label: {
                    Text(m.rawValue)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7.5)
                        .background(active ? WQTheme.accent : WQTheme.surfaceMuted)
                        .foregroundStyle(active ? WQTheme.onAccent : .primary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private var digestScrollView: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if chatFilterOptions.count > 2 {
                    chatFilterBar
                }

                if filteredRecords.isEmpty {
                    emptyState
                } else {
                    ForEach(filteredRecords) { rec in
                        RexSummaryDigestCard(
                            record: rec,
                            onOpen: { activeRecord = rec },
                            onDelete: { model.deleteSummary(rec) }
                        )
                    }
                }
            }
            .padding(.horizontal, 15)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
    }

    private var chatFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(chatFilterOptions, id: \.self) { name in
                    let active = (selectedChatFilter == name)
                    Button {
                        withAnimation(.snappy(duration: 0.18)) { selectedChatFilter = name }
                    } label: {
                        Text(name)
                            .font(.caption.weight(active ? .bold : .medium))
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(active ? WQTheme.accent : WQTheme.cardBackground)
                            .foregroundStyle(active ? WQTheme.onAccent : .primary)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(active ? 0 : 0.08), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.richtext")
                .font(.system(size: 36))
                .foregroundStyle(WQTheme.accent.opacity(0.85))
            Text("还没有群聊日报")
                .font(.headline)
            Text("在「会话」页勾选聊天或点「一键分析」，AI 会生成包含热点、教程资源、金句问答、话唠榜、熬夜冠军与热门词云的深度日报。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .rexCard()
    }
}

private struct RexSummaryDigestCard: View {
    let record: SummaryRecord
    let onOpen: () -> Void
    let onDelete: () -> Void

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ChatAvatarView(name: record.chatName, category: .work, isGroup: true, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.chatName)
                            .font(.system(.subheadline, design: .rounded).weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(Self.fmt.string(from: record.createdAt))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let mood = record.digest?.moodTag, !mood.isEmpty {
                        RexBadge(text: mood, icon: "waveform", color: WQTheme.accent)
                    }
                    RexBadge(text: "\(record.msgCount)条 · \(record.windowLabel)", color: WQTheme.teal)
                }

                if let d = record.digest {
                    Text(d.headline)
                        .font(.system(.body, design: .rounded).weight(.bold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(2)

                    if !d.topics.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(d.topics.prefix(3).enumerated()), id: \.offset) { idx, t in
                                HStack(alignment: .top, spacing: 6) {
                                    Text("0\(idx + 1)")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(WQTheme.accent)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(WQTheme.accent.opacity(0.14))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                    Text(t.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary.opacity(0.9))
                                        .lineLimit(1)
                                    if let c = t.conclusion, !c.isEmpty {
                                        Text("· \(c)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !d.topics.isEmpty {
                                RexBadge(text: "\(d.topics.count) 热点", icon: "flame.fill", color: WQTheme.accent)
                            }
                            if !d.resources.isEmpty {
                                RexBadge(text: "\(d.resources.count) 资源", icon: "book.closed.fill", color: WQTheme.teal)
                            }
                            if !d.qaPairs.isEmpty {
                                RexBadge(text: "\(d.qaPairs.count) 问答", icon: "questionmark.bubble.fill", color: WQTheme.violet)
                            }
                            if let top1 = d.topSpeakers.first {
                                RexBadge(text: "话唠 \(top1.name)", icon: "trophy.fill", color: WQTheme.amber)
                            }
                            if !d.decisions.isEmpty {
                                RexBadge(text: "\(d.decisions.count) 决策", icon: "checkmark.seal.fill", color: WQTheme.emerald)
                            }
                        }
                    }
                } else {
                    MarkdownBlocksView(markdown: String(record.markdown.prefix(240)))
                        .lineLimit(4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rexCard(padding: 14)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("阅读完整日报", systemImage: "doc.text.magnifyingglass", action: onOpen)
            Button("复制 Markdown", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = "# \(record.chatName) (\(record.windowLabel))\n\n\(record.markdown)"
            }
            if let d = record.digest {
                Button("复制 HTML 日报", systemImage: "chevron.left.forwardslash.chevron.right") {
                    UIPasteboard.general.string = d.toHTML(chatName: record.chatName, windowLabel: record.windowLabel, msgCount: record.msgCount, createdAt: record.createdAt)
                }
            }
            Button("删除", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Immersive Daily Report Reader

struct SummaryDetailSheet: View {
    let record: SummaryRecord
    @Environment(\.dismiss) private var dismiss
    @State private var copiedLabel: String?

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private var heatColors: [Color] {
        [WQTheme.accent, WQTheme.teal, WQTheme.violet, WQTheme.amber, WQTheme.emerald]
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RexBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let copiedLabel {
                            Text(copiedLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(WQTheme.accent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .rexCard(padding: 10, cornerRadius: 14)
                        }

                        if let d = record.digest {
                            structuredDigestContent(d)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    RexBadge(text: record.windowLabel, color: WQTheme.accent)
                                    RexBadge(text: "\(record.msgCount) 条消息", color: WQTheme.teal)
                                    Spacer()
                                    Text(Self.fmt.string(from: record.createdAt))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Divider()
                                MarkdownBlocksView(markdown: record.markdown)
                            }
                            .rexCard()
                        }
                    }
                    .padding(14)
                    .padding(.bottom, 20)
                }
            }
            .navigationTitle(record.chatName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("复制 Markdown", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = "# \(record.chatName) (\(record.windowLabel))\n\n\(record.markdown)"
                            copiedLabel = "已复制 Markdown 日报"
                        }
                        if let d = record.digest {
                            Button("复制分享版 HTML", systemImage: "globe") {
                                UIPasteboard.general.string = d.toHTML(chatName: record.chatName, windowLabel: record.windowLabel, msgCount: record.msgCount, createdAt: record.createdAt)
                                copiedLabel = "已复制独立 HTML 页面代码"
                            }
                        }
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                            .font(.subheadline)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: "# \(record.chatName) (\(record.windowLabel))\n\n\(record.markdown)") {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func structuredDigestContent(_ d: SummaryDigest) -> some View {
        // 1. Hero Daily Report Header Card
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    RexBadge(text: d.moodTag, icon: "sparkles", color: WQTheme.accent)
                    if let mode = d.reportMode, !mode.isEmpty {
                        RexBadge(text: mode.replacingOccurrences(of: "群", with: ""), color: WQTheme.violet)
                    }
                    RexBadge(text: record.windowLabel, icon: "clock", color: WQTheme.teal)
                    RexBadge(text: "\(record.msgCount) 条消息", color: .secondary)
                    if let active = d.activeUserCount, active > 0 {
                        RexBadge(text: "\(active) 人发言", icon: "person.2.fill", color: .secondary)
                    }
                }
            }

            Text(d.headline)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .lineSpacing(3)

            if !d.participants.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(d.participants, id: \.self) { p in
                            Text(p)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(WQTheme.surfaceMuted)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            if let span = d.timeSpan, !span.isEmpty {
                Text("统计时段：\(span)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let s = record.rangeStart, let e = record.rangeEnd {
                Text("消息时间窗：\(Self.fmt.string(from: s)) — \(Self.fmt.string(from: e))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .rexCard(padding: 16)

        // 2. Topic Heat Visualization (from 群聊日报 V1)
        let heatedTopics = d.topics.filter { ($0.heatPercent ?? 0) > 0 }
        if !heatedTopics.isEmpty {
            VStack(alignment: .leading, spacing: 11) {
                sectionHeader(title: "话题热度分布", icon: "chart.bar.fill", color: WQTheme.accent)
                ForEach(Array(heatedTopics.enumerated()), id: \.offset) { idx, t in
                    HeatProgressBar(
                        title: t.title,
                        percent: t.heatPercent ?? 20,
                        countText: t.mentionCount.map { "\($0)条" },
                        color: heatColors[idx % heatColors.count]
                    )
                }
            }
            .rexCard(padding: 15)
        }

        // 3. Hot Topic Cards
        if !d.topics.isEmpty {
            sectionHeader(title: "讨论热点（\(d.topics.count)）", icon: "flame.fill", color: WQTheme.accent)
                .padding(.horizontal, 4)

            ForEach(Array(d.topics.enumerated()), id: \.offset) { idx, topic in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(String(format: "%02d", idx + 1))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(WQTheme.onAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(WQTheme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                        Text(topic.title)
                            .font(.system(.headline, design: .rounded).weight(.bold))

                        Spacer()

                        if let cat = topic.category, !cat.isEmpty {
                            RexBadge(text: cat, color: WQTheme.teal)
                        }
                    }

                    if !topic.participants.isEmpty {
                        Text("参与：" + topic.participants.joined(separator: "、"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Text(topic.detail)
                        .font(.subheadline)
                        .lineSpacing(3.5)
                        .foregroundStyle(.primary.opacity(0.93))
                        .textSelection(.enabled)

                    if !topic.keywords.isEmpty {
                        WrapFlowLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(topic.keywords, id: \.self) { kw in
                                Text("#\(kw)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(WQTheme.surfaceMuted)
                                    .foregroundStyle(.secondary)
                                    .clipShape(Capsule())
                            }
                        }
                    }

                    if let conc = topic.conclusion, !conc.isEmpty {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(WQTheme.accent)
                                .padding(.top, 2)
                            Text("进展/结论：\(conc)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(WQTheme.accent)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WQTheme.accent.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    if let quote = topic.quote, !quote.isEmpty {
                        HStack(alignment: .top, spacing: 9) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(WQTheme.accent.opacity(0.75))
                                .frame(width: 3)
                            Text(quote)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WQTheme.surfaceMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .rexCard(padding: 15)
            }
        }

        // 4. Tutorials & Resource Shares
        if !d.resources.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader(title: "实用教程与资源分享（\(d.resources.count)）", icon: "book.closed.fill", color: WQTheme.teal)
                ForEach(d.resources) { r in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            RexBadge(text: r.type, color: WQTheme.accent)
                            Text(r.title)
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            Text(r.sharer)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(r.summary)
                            .font(.caption)
                            .foregroundStyle(.primary.opacity(0.9))
                        ForEach(r.keyPoints, id: \.self) { pt in
                            HStack(alignment: .top, spacing: 6) {
                                Circle().fill(WQTheme.accent).frame(width: 5, height: 5).padding(.top, 6)
                                Text(pt).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if let u = r.url, let url = URL(string: u) {
                            Link(destination: url) {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.up.right.square.fill")
                                    Text(u).lineLimit(1)
                                    Spacer()
                                }
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(WQTheme.accent.opacity(0.11))
                                .foregroundStyle(WQTheme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                        }
                    }
                    .padding(12)
                    .background(WQTheme.surfaceMuted.opacity(0.75))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .rexCard(padding: 15)
        }

        // 5. Important Messages / Announcements
        if !d.importantMessages.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "重要消息汇总", icon: "megaphone.fill", color: WQTheme.amber)
                ForEach(d.importantMessages) { m in
                    let pColor: Color = (m.priority == "high") ? WQTheme.coral : WQTheme.amber
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            RexBadge(text: m.kind, color: pColor)
                            Text(m.sender).font(.caption.weight(.bold))
                            Spacer()
                            if let tm = m.time, !tm.isEmpty {
                                Text(tm).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Text(m.content)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(pColor.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .rexCard(padding: 15)
        }

        // 6. Decisions
        if !d.decisions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "已拍板决策", icon: "checkmark.seal.fill", color: WQTheme.accent)
                ForEach(Array(d.decisions.enumerated()), id: \.offset) { _, dec in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(WQTheme.accent)
                            .padding(.top, 2)
                        Text(dec)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rexCard()
        }

        // 7. Fun Dialogues / Golden Quotes
        if !d.dialogues.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "有趣对话与金句", icon: "quote.bubble.fill", color: WQTheme.violet)
                ForEach(d.dialogues) { dq in
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(dq.lines, id: \.self) { line in
                            Text(line)
                                .font(.caption)
                                .foregroundStyle(.primary.opacity(0.92))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(WQTheme.surfaceMuted)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles").font(.caption2).foregroundStyle(WQTheme.accent)
                            Text(dq.highlight).font(.caption.weight(.semibold)).foregroundStyle(WQTheme.accent)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .rexCard(padding: 15)
        }

        // 8. Q&A Pairs
        if !d.qaPairs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "群内问题与解答", icon: "questionmark.circle.fill", color: WQTheme.teal)
                ForEach(d.qaPairs) { qa in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .top, spacing: 6) {
                            RexBadge(text: "Q", color: WQTheme.amber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(qa.asker).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                                Text(qa.question).font(.subheadline.weight(.semibold))
                            }
                        }
                        HStack(alignment: .top, spacing: 6) {
                            RexBadge(text: "A", color: WQTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(qa.responder) · 最佳回答").font(.caption2.weight(.bold)).foregroundStyle(WQTheme.accent)
                                Text(qa.answer).font(.caption).foregroundStyle(.primary.opacity(0.92))
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WQTheme.accent.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .rexCard(padding: 15)
        }

        // 9. Open Questions
        if !d.openQuestions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "悬而未决 / 待跟进分歧", icon: "exclamationmark.bubble.fill", color: WQTheme.amber)
                ForEach(Array(d.openQuestions.enumerated()), id: \.offset) { _, q in
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(WQTheme.amber)
                            .frame(width: 6, height: 6)
                            .padding(.top, 6)
                        Text(q)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rexCard()
        }

        // 10. Top Speakers Leaderboard (话唠榜)
        if !d.topSpeakers.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "话唠榜", icon: "trophy.fill", color: WQTheme.amber)
                ForEach(Array(d.topSpeakers.enumerated()), id: \.offset) { idx, sp in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(idx + 1)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .frame(width: 24, height: 24)
                            .background(idx == 0 ? WQTheme.accent : WQTheme.surfaceMuted)
                            .foregroundStyle(idx == 0 ? WQTheme.onAccent : .primary)
                            .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(sp.name).font(.subheadline.weight(.bold))
                                Spacer()
                                Text("\(sp.count) 条")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(WQTheme.accent)
                            }
                            if !sp.traits.isEmpty || !sp.words.isEmpty {
                                WrapFlowLayout(spacing: 5, lineSpacing: 5) {
                                    ForEach(sp.traits, id: \.self) { tr in
                                        RexBadge(text: tr, color: WQTheme.teal)
                                    }
                                    ForEach(sp.words, id: \.self) { w in
                                        RexBadge(text: "“\(w)”", color: .secondary)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
            .rexCard(padding: 15)
        }

        // 11. Night Owl Champion (熬夜冠军 23:00-06:00)
        if let owl = d.nightOwl {
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader(title: "熬夜冠军 (23:00-06:00)", icon: "moon.stars.fill", color: WQTheme.amber)
                HStack(spacing: 10) {
                    Text("👑")
                        .font(.system(size: 28))
                        .frame(width: 44, height: 44)
                        .background(WQTheme.amber.opacity(0.14))
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(owl.name).font(.headline)
                            RexBadge(text: owl.title, color: WQTheme.amber)
                        }
                        Text("最晚活跃 \(owl.latestTime) · 深夜发言 \(owl.lateCount) 条")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if !owl.lastMessage.isEmpty {
                    Text("“\(owl.lastMessage)”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WQTheme.surfaceMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .rexCard(padding: 15)
        }

        // 12. Hot Word Cloud (热门词云)
        if !d.wordCloud.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "热门词云", icon: "cloud.fill", color: WQTheme.accent)
                WrapFlowLayout(spacing: 7, lineSpacing: 8) {
                    ForEach(d.wordCloud) { item in
                        let w = max(1, min(5, item.weight))
                        let fontSize: CGFloat = 11.5 + CGFloat(w) * 1.8
                        let color: Color = w >= 4 ? WQTheme.accent : (w == 3 ? WQTheme.teal : .secondary)
                        Text(item.word)
                            .font(.system(size: fontSize, weight: w >= 4 ? .bold : .semibold, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(color.opacity(w >= 4 ? 0.16 : 0.10))
                            .foregroundStyle(color)
                            .clipShape(Capsule())
                    }
                }
            }
            .rexCard(padding: 15)
        }
    }

    private func sectionHeader(title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(color)
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
        }
    }
}

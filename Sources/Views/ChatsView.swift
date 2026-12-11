import SwiftUI

enum ChatSortOrder: String, CaseIterable, Identifiable {
    case recent = "最近活跃"
    case messageCount = "消息最多"
    case name = "按名称"

    var id: String { rawValue }
}

enum ChatDefaultScope: String, CaseIterable, Identifiable {
    case autoWatched = "优先重点关注"
    case alwaysAll = "始终全部会话"

    var id: String { rawValue }
}

struct ChatsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    @AppStorage("chats_defaultScope") private var defaultScopeRaw = ChatDefaultScope.autoWatched.rawValue
    @AppStorage("chats_sortOrder") private var sortOrderRaw = ChatSortOrder.recent.rawValue
    @AppStorage("chats_showHeroCard") private var showHeroCard = true
    @AppStorage("chats_showCachedBadge") private var showCachedBadge = true
    @AppStorage("chats_showUnreadDot") private var showUnreadDot = true
    @AppStorage("chats_customGroups") private var customGroupsRaw = "投研,AI学习,核心项目"

    @State private var scope: Scope = .watched
    @State private var didInitScope = false
    @State private var searchText = ""
    @State private var filter: FilterOption = .all
    @State private var editingChat: ChatItem?
    @State private var renamingChat: ChatItem?
    @State private var renameDraft = ""
    @State private var activeWorkspaceChat: ChatItem?
    @State private var analysisTargets: [ChatItem]?
    @State private var showAnalysisSheet = false
    @State private var showChatsConfig = false
    @State private var lastReport: UnifiedRunReport?

    enum Scope: String, CaseIterable {
        case watched = "重点关注"
        case all = "全部会话"
    }

    enum FilterOption: Hashable {
        case all
        case customGroup(String)
        case category(ChatCategory)
        case tag(String)
        case hidden

        var title: String {
            switch self {
            case .all: return "全部"
            case .customGroup(let g): return "📁 \(g)"
            case .category(let c): return c.rawValue
            case .tag(let t): return "#\(t)"
            case .hidden: return "已隐藏"
            }
        }
    }

    private var customGroups: [String] {
        let configured = customGroupsRaw
            .components(separatedBy: CharacterSet(charactersIn: ",，\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let used = model.chats.compactMap(\.customGroup).filter { !$0.isEmpty }
        var seen: Set<String> = []
        return (configured + used).filter { seen.insert($0).inserted }
    }

    private var sortOrder: ChatSortOrder {
        ChatSortOrder(rawValue: sortOrderRaw) ?? .recent
    }

    private var availableTags: [String] {
        Array(Set(model.chats.flatMap(\.tags))).sorted()
    }

    private var visibleChats: [ChatItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = model.chats.filter { chat in
            if scope == .watched && q.isEmpty {
                return chat.watched && !chat.hidden
            }
            let matchFilter: Bool
            switch filter {
            case .all: matchFilter = !chat.hidden
            case .customGroup(let g): matchFilter = !chat.hidden && chat.customGroup == g
            case .category(let c): matchFilter = !chat.hidden && chat.category == c
            case .tag(let t): matchFilter = !chat.hidden && chat.tags.contains(t)
            case .hidden: matchFilter = chat.hidden
            }
            guard matchFilter else { return false }
            if q.isEmpty { return true }
            return chat.name.localizedCaseInsensitiveContains(q)
                || chat.resolvedName.localizedCaseInsensitiveContains(q)
                || (chat.customGroup?.localizedCaseInsensitiveContains(q) ?? false)
                || chat.tags.contains(where: { $0.localizedCaseInsensitiveContains(q) })
        }

        return filtered.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned && !b.pinned }
            if scope == .all && a.watched != b.watched && sortOrder == .recent {
                return a.watched && !b.watched
            }
            switch sortOrder {
            case .recent:
                let ta = a.lastMessageTime?.timeIntervalSince1970 ?? 0
                let tb = b.lastMessageTime?.timeIntervalSince1970 ?? 0
                if ta != tb { return ta > tb }
                return a.messageCount > b.messageCount
            case .messageCount:
                if a.messageCount != b.messageCount { return a.messageCount > b.messageCount }
                return (a.lastMessageTime?.timeIntervalSince1970 ?? 0) > (b.lastMessageTime?.timeIntervalSince1970 ?? 0)
            case .name:
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }

    /// Computes a 7-day activity histogram (Mon..Sun) from active chats & generated records.
    private var weeklyActivityValues: [Double] {
        var buckets = [Double](repeating: 1.0, count: 7)
        let cal = Calendar.current
        for chat in model.chats.prefix(120) {
            guard let t = chat.lastMessageTime,
                  t > Date().addingTimeInterval(-7 * 86_400) else { continue }
            // weekday: 1=Sun, 2=Mon ... 7=Sat -> convert to 0=Mon..6=Sun
            let wd = cal.component(.weekday, from: t)
            let idx = (wd + 5) % 7
            buckets[idx] += 1
        }
        return buckets
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RexBackdrop()

                ScrollView {
                    LazyVStack(spacing: 12) {
                        if searchText.isEmpty && showHeroCard {
                            rexHeroOverviewCard
                        }

                        scopeSwitchRow

                        if scope == .all {
                            categoryBar
                        }

                        if let report = lastReport {
                            reportBanner(report)
                        }

                        if let err = model.loadError {
                            Text(err).font(.caption).foregroundStyle(WQTheme.coral).rexCard()
                        }
                        if let warn = model.loadWarning {
                            Text(warn).font(.caption).foregroundStyle(WQTheme.amber).rexCard()
                        }

                        if visibleChats.isEmpty {
                            emptyPlaceholder
                        } else {
                            ForEach(visibleChats) { chat in
                                RexChatCard(
                                    chat: chat,
                                    isSelected: model.selected.contains(chat.id),
                                    showCachedBadge: showCachedBadge,
                                    showUnreadDot: showUnreadDot,
                                    onToggleSelect: { toggleSelection(chat.id) },
                                    onToggleWatch: { model.toggleWatched(chat) },
                                    onQuickRename: {
                                        renameDraft = chat.isCustomNamed ? chat.name : ""
                                        renamingChat = chat
                                    },
                                    onOpenWorkspace: { activeWorkspaceChat = chat },
                                    onQuickAnalyze: {
                                        analysisTargets = [chat]
                                        showAnalysisSheet = true
                                    },
                                    onEdit: { editingChat = chat }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 15)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                }
            }
            .safeAreaInset(edge: .bottom) {
                floatingActionBar
            }
            .navigationTitle("会话")
            .searchable(text: $searchText, prompt: "搜索群名、自定义名称、分组或标签")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !model.selected.isEmpty {
                        Button("清空(\(model.selected.count))") {
                            model.selected.removeAll()
                        }
                        .font(.caption.weight(.semibold))
                    }
                    Button {
                        showChatsConfig = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    Button {
                        model.reloadChats(rescanLiveIfNeeded: true)
                    } label: {
                        if model.isSyncingWeChat {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                    }
                }
            }
            .sheet(isPresented: $showChatsConfig) {
                ChatsConfigSheet()
            }
            .alert("自定义会话名称", isPresented: Binding(
                get: { renamingChat != nil },
                set: { if !$0 { renamingChat = nil } }
            )) {
                TextField("输入好记的名称（留空恢复默认）", text: $renameDraft)
                Button("保存") {
                    if let target = renamingChat {
                        model.quickRename(chat: target, newName: renameDraft)
                    }
                    renamingChat = nil
                }
                if renamingChat?.isCustomNamed == true {
                    Button("恢复默认名称") {
                        if let target = renamingChat {
                            model.quickRename(chat: target, newName: "")
                        }
                        renamingChat = nil
                    }
                }
                Button("取消", role: .cancel) { renamingChat = nil }
            } message: {
                if let c = renamingChat {
                    Text("原始识别名：\(c.resolvedName)")
                }
            }
            .sheet(item: $editingChat) { chat in
                ChatEditSheet(chat: chat, availableGroups: customGroups) { result in
                    model.saveChatMeta(
                        chatID: chat.id,
                        customName: result.customName,
                        customCategory: result.category.rawValue,
                        customGroup: result.customGroup,
                        customPrompt: result.customPrompt,
                        reportMode: result.reportMode,
                        modelProfileID: result.modelProfileID,
                        watched: result.watched,
                        pinned: result.pinned,
                        hidden: result.hidden
                    )
                    if let newGroup = result.customGroup, !newGroup.isEmpty, !customGroups.contains(newGroup) {
                        let list = customGroups + [newGroup]
                        customGroupsRaw = list.joined(separator: ",")
                    }
                }
            }
            .sheet(item: $activeWorkspaceChat) { chat in
                ChatWorkspaceSheet(
                    chat: model.chats.first(where: { $0.id == chat.id }) ?? chat,
                    onRequestRename: { target in
                        activeWorkspaceChat = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            renameDraft = target.isCustomNamed ? target.name : ""
                            renamingChat = target
                        }
                    },
                    onAnalyze: { target in
                        activeWorkspaceChat = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            analysisTargets = [target]
                            showAnalysisSheet = true
                        }
                    }
                )
            }
            .sheet(isPresented: $showAnalysisSheet) {
                UnifiedAnalysisSheet(chats: analysisTargets ?? model.selectedChats) { report in
                    lastReport = report
                    model.selected.removeAll()
                    model.reloadChats()
                }
            }
            .onChange(of: model.chats) { _, newChats in
                if !didInitScope && !newChats.isEmpty {
                    didInitScope = true
                    let pref = ChatDefaultScope(rawValue: defaultScopeRaw) ?? .autoWatched
                    scope = (pref == .alwaysAll) ? .all : (newChats.contains(where: \.watched) ? .watched : .all)
                }
            }
            .onAppear {
                if !didInitScope && !model.chats.isEmpty {
                    didInitScope = true
                    let pref = ChatDefaultScope(rawValue: defaultScopeRaw) ?? .autoWatched
                    scope = (pref == .alwaysAll) ? .all : (model.chats.contains(where: \.watched) ? .watched : .all)
                }
            }
        }
    }

    // MARK: - Rex Hero Overview Card

    private var rexHeroOverviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(WQTheme.amber)
                    Text("近 7 日会话脉搏")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                RexStatusDot(
                    text: Snapshot.exists ? "微信已连接" : "离线缓存就绪",
                    active: Snapshot.exists || !model.chats.isEmpty
                )
            }

            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    metricLine(num: "\(model.watchedChats.count)", unit: "个重点关注")
                    metricLine(num: "\(model.openTodoCount)", unit: "项待处理事项")
                    metricLine(num: "\(model.summaries.count)", unit: "篇深度纪要")
                }
                Spacer()
                RexWeeklyBarChart(values: weeklyActivityValues)
            }

            if !model.watchedChats.isEmpty {
                Button {
                    analysisTargets = model.watchedChats
                    showAnalysisSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                        Text("一键分析重点关注 (\(model.watchedChats.count))")
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(WQTheme.accent)
                    .foregroundStyle(WQTheme.onAccent)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .rexCard(padding: 16, cornerRadius: 22)
    }

    private func metricLine(num: String, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(num)
                .font(.system(size: 22, weight: .bold, design: .rounded))
            Text(unit)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var scopeSwitchRow: some View {
        HStack(spacing: 9) {
            scopePill(.watched, title: "★ 重点关注 (\(model.watchedChats.count))")
            scopePill(.all, title: "全部会话 (\(model.chats.filter { !$0.hidden }.count))")
            Spacer()
        }
    }

    private func scopePill(_ target: Scope, title: String) -> some View {
        let active = (scope == target)
        return Button {
            withAnimation(.snappy(duration: 0.2)) { scope = target }
        } label: {
            Text(title)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(active ? WQTheme.accent : WQTheme.surfaceMuted)
                .foregroundStyle(active ? WQTheme.onAccent : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                filterChip(.all)
                ForEach(customGroups, id: \.self) { grp in
                    filterChip(.customGroup(grp))
                }
                ForEach(ChatCategory.allCases) { cat in
                    filterChip(.category(cat))
                }
                ForEach(availableTags, id: \.self) { tag in
                    filterChip(.tag(tag))
                }
                filterChip(.hidden)
            }
        }
    }

    private func filterChip(_ opt: FilterOption) -> some View {
        let active = (filter == opt)
        return Button {
            filter = opt
        } label: {
            Text(opt.title)
                .font(.caption2.weight(active ? .bold : .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? WQTheme.accent.opacity(0.22) : Color.primary.opacity(0.055))
                .foregroundStyle(active ? WQTheme.accent : .secondary)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(active ? WQTheme.accent.opacity(0.45) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func reportBanner(_ r: UnifiedRunReport) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Image(systemName: r.errors.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(r.errors.isEmpty ? WQTheme.emerald : WQTheme.amber)
                Text("分析完成 · 成功 \(r.processedChats) 个会话")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Button {
                    withAnimation { lastReport = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if r.createdSummaries > 0 {
                        Button { model.activeTab = 3 } label: {
                            RexBadge(text: "总结 +\(r.createdSummaries) →", icon: "doc.richtext", color: WQTheme.accent)
                        }
                    }
                    if r.createdTodos > 0 {
                        Button { model.activeTab = 1 } label: {
                            RexBadge(text: "待办 +\(r.createdTodos) →", icon: "checklist", color: WQTheme.coral)
                        }
                    }
                    if r.createdInspirations > 0 {
                        Button { model.activeTab = 2 } label: {
                            RexBadge(text: "灵感 +\(r.createdInspirations) →", icon: "lightbulb.fill", color: WQTheme.violet)
                        }
                    }
                    if r.ocrImagesCount > 0 {
                        RexBadge(text: "识图 \(r.ocrImagesCount) 张", icon: "text.viewfinder", color: WQTheme.teal)
                    }
                }
            }

            if !r.errors.isEmpty {
                Text(r.errors.joined(separator: "\n"))
                    .font(.caption2)
                    .foregroundStyle(WQTheme.coral)
                    .textSelection(.enabled)
            }
        }
        .rexCard(padding: 13)
    }

    private var emptyPlaceholder: some View {
        VStack(spacing: 12) {
            Image(systemName: scope == .watched ? "star.circle.fill" : "tray.fill")
                .font(.system(size: 38))
                .foregroundStyle(WQTheme.accent)

            if model.chats.isEmpty {
                Text("还没有同步到微信会话")
                    .font(.headline)
                Text("点右上角同步图标直接扫描微信容器，或前往「设置」切换微信号。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("立即扫描微信") {
                    model.reloadChats(rescanLiveIfNeeded: true)
                }
                .buttonStyle(.borderedProminent)
            } else if scope == .watched {
                Text("还没有「重点关注」会话")
                    .font(.headline)
                Text("切到「全部会话」点亮常看群聊右侧的 ★，即可固定在首页并离线缓存聊天记录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("去全部会话挑选") {
                    withAnimation { scope = .all }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("没有匹配的会话")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .rexCard()
    }

    @ViewBuilder
    private var floatingActionBar: some View {
        if !model.selectedChats.isEmpty {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选 \(model.selectedChats.count) 个会话")
                        .font(.subheadline.weight(.bold))
                    Text(model.selectedChats.prefix(2).map(\.name).joined(separator: "、") + (model.selectedChats.count > 2 ? " 等" : ""))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    analysisTargets = model.selectedChats
                    showAnalysisSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                        Text("开始分析")
                    }
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(WQTheme.accent)
                    .foregroundStyle(WQTheme.onAccent)
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 6)
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
    }

    private func toggleSelection(_ id: String) {
        withAnimation(.snappy(duration: 0.18)) {
            if model.selected.contains(id) {
                model.selected.remove(id)
            } else {
                model.selected.insert(id)
            }
        }
    }
}

// MARK: - Rex Chat Card (With 1-Tap Custom Name & Smart Avatar)

private struct RexChatCard: View {
    let chat: ChatItem
    let isSelected: Bool
    var showCachedBadge: Bool = true
    var showUnreadDot: Bool = true
    let onToggleSelect: () -> Void
    let onToggleWatch: () -> Void
    let onQuickRename: () -> Void
    let onOpenWorkspace: () -> Void
    let onQuickAnalyze: () -> Void
    let onEdit: () -> Void

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggleSelect) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(isSelected ? WQTheme.accentBlue : Color.secondary.opacity(0.42))
            }
            .buttonStyle(.plain)

            ChatAvatarView(
                name: chat.name,
                category: chat.category,
                isGroup: chat.isGroup,
                isUnrecognized: chat.isUnrecognized
            )
            .onTapGesture(perform: onOpenWorkspace)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if chat.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(WQTheme.amber)
                    }
                    Text(chat.name)
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Button(action: onQuickRename) {
                        Image(systemName: "pencil.line")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(chat.isUnrecognized ? WQTheme.amber : Color.secondary.opacity(0.55))
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 2)

                    if let t = chat.lastMessageTime {
                        Text(shortTime(t))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Button(action: onToggleWatch) {
                        Image(systemName: chat.watched ? "star.fill" : "star")
                            .font(.system(size: 14))
                            .foregroundStyle(chat.watched ? WQTheme.amber : Color.secondary.opacity(0.38))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 5) {
                    if chat.isUnrecognized {
                        Button(action: onQuickRename) {
                            RexBadge(text: "点此命名", icon: "pencil", color: WQTheme.amber)
                        }
                        .buttonStyle(.plain)
                    } else {
                        RexBadge(text: chat.category.rawValue, color: WQTheme.categoryColor(chat.category))
                    }

                    if let grp = chat.customGroup, !grp.isEmpty {
                        RexBadge(text: grp, icon: "folder.fill", color: WQTheme.accent)
                    }

                    if chat.hasCustomAnalysisConfig {
                        RexBadge(text: "定制", icon: "slider.horizontal.3", color: WQTheme.teal)
                    }

                    if chat.isCustomNamed {
                        RexBadge(text: "已改名", color: WQTheme.violet)
                    }

                    ForEach(chat.tags.prefix(1), id: \.self) { tag in
                        RexBadge(text: "#\(tag)", color: .secondary)
                    }

                    if showCachedBadge && chat.cachedMessageCount > 0 {
                        RexBadge(text: "缓存\(chat.cachedMessageCount)", icon: "internaldrive", color: WQTheme.teal)
                    }

                    Spacer(minLength: 0)

                    if showUnreadDot && chat.hasNewSinceLastRun {
                        Circle()
                            .fill(WQTheme.accent)
                            .frame(width: 6, height: 6)
                    }
                    Text(formatCount(chat.messageCount))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpenWorkspace)
        }
        .rexCard(padding: 13, cornerRadius: 20)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isSelected ? WQTheme.accentBlue.opacity(0.75) : .clear, lineWidth: 1.5)
        )
        .contextMenu {
            Button("自定义名称 ✎", systemImage: "character.cursor.ibeam", action: onQuickRename)
            Button("浏览历史聊天记录", systemImage: "clock.arrow.circlepath", action: onOpenWorkspace)
            Button("立即分析此会话", systemImage: "sparkles", action: onQuickAnalyze)
            Button(chat.watched ? "取消重点关注" : "设为重点关注 ★", systemImage: chat.watched ? "star.slash" : "star.fill", action: onToggleWatch)
            Button("单会话自定义配置（分组 / 提示词 / 模型）…", systemImage: "slider.horizontal.3", action: onEdit)
        }
    }

    private func formatCount(_ n: Int) -> String {
        if n >= 10_000 {
            return String(format: "%.1fw条", Double(n) / 10_000.0)
        }
        return "\(n)条"
    }

    private func shortTime(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return f.string(from: date)
        }
        return Self.dateFmt.string(from: date)
    }
}

// MARK: - Unified Analysis Sheet (Supports 90d / 180d / All / Custom Dates > 30d + Safety Cap)

struct UnifiedAnalysisSheet: View {
    let chats: [ChatItem]
    let onCompleted: (UnifiedRunReport) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("autoNotifyTodos") private var autoNotifyTodos = true

    @State private var options = AnalysisOptions.fromDefaults()
    @State private var estimate: PipelineEstimate?
    @State private var estimating = false
    @State private var running = false
    @State private var progress = ""
    @State private var errorText: String?

    private var activeModelLabel: String {
        let p = LLMConfigStore.activeProfile
        return "\(p.name) (\(p.model))"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RexBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // Target chats
                        VStack(alignment: .leading, spacing: 6) {
                            Text("已选会话（\(chats.count)）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(chats.map(\.name).joined(separator: "、"))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .rexCard()

                        // Extended Time Range (>30 days + Custom Dates)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("时间范围（支持 30 天以前及任意历史区间）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 8)], spacing: 8) {
                                ForEach(AnalysisRange.allCases) { r in
                                    let active = (options.range == r)
                                    Button {
                                        options.range = r
                                    } label: {
                                        Text(r.rawValue)
                                            .font(.caption.weight(.bold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .background(active ? WQTheme.accent : WQTheme.surfaceMuted)
                                            .foregroundStyle(active ? WQTheme.onAccent : .primary)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if options.range == .custom {
                                Divider().padding(.vertical, 2)
                                DatePicker("起始日期", selection: $options.customStart, in: ...Date(), displayedComponents: [.date])
                                    .font(.subheadline)
                                DatePicker("结束日期", selection: $options.customEnd, in: ...Date(), displayedComponents: [.date])
                                    .font(.subheadline)
                            }

                            Divider().padding(.vertical, 2)
                            HStack {
                                Text("单群条数保护")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Picker("条数上限", selection: $options.messageCap) {
                                    ForEach(MessageCapOption.allCases) { cap in
                                        Text(cap.label).tag(cap)
                                    }
                                }
                                .pickerStyle(.menu)
                            }
                        }
                        .rexCard()

                        // One-Pass Toggles
                        VStack(alignment: .leading, spacing: 11) {
                            HStack {
                                Text("联合提取模块")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                RexBadge(text: "单次请求全返回", icon: "bolt.fill", color: WQTheme.emerald)
                            }

                            Toggle(isOn: $options.wantSummary) {
                                Label("群聊日报总结（热点 / 资源 / 金句 / 话唠榜 / 词云）", systemImage: "doc.richtext")
                                    .font(.subheadline)
                            }
                            if options.wantSummary {
                                Picker("日报模式", selection: $options.reportMode) {
                                    ForEach(ReportMode.allCases) { m in
                                        Text(m.rawValue).tag(m)
                                    }
                                }
                                .pickerStyle(.segmented)
                                Text(options.reportMode == .full
                                     ? "完整版：热点话题 + 教程资源 + 重要消息 + 金句问答 + 话唠榜 + 熬夜冠军 + 词云"
                                     : "简化版：最多 3 个热点 + 重要消息 + 话唠榜前 3 + 精简词云")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Toggle(isOn: $options.wantTodos) {
                                Label("提取待办事项 + 本地通知", systemImage: "checklist")
                                    .font(.subheadline)
                            }
                            Toggle(isOn: $options.wantInspirations) {
                                Label("提炼灵感票根 & 分享链接", systemImage: "lightbulb.max")
                                    .font(.subheadline)
                            }
                            Divider()
                            Toggle(isOn: $options.enableImageOCR) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label("识别聊天图片文字 (本地离线 OCR)", systemImage: "text.viewfinder")
                                        .font(.subheadline)
                                    Text("iPhone 本地神经网络提取截图/海报文字，不上传原图")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Divider()
                            VStack(alignment: .leading, spacing: 6) {
                                Text("临时补充要求（可选，会自动与单会话专属提示词合并）")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                TextField("例如：重点整理提到的工具链接和价格", text: $options.extraInstruction, axis: .vertical)
                                    .font(.caption)
                                    .lineLimit(1...3)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(WQTheme.surfaceMuted)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                        .tint(WQTheme.accent)
                        .rexCard()

                        // Pre-flight Estimate
                        if estimating {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(progress.isEmpty ? "正在检索并清洗消息…" : progress)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .rexCard()
                        } else if let est = estimate {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 6) {
                                    RexBadge(text: "\(est.activeChats)/\(est.totalChats) 活跃会话", color: WQTheme.accent)
                                    RexBadge(text: "\(est.totalMessages) 条有效消息", color: WQTheme.teal)
                                    if est.ocrRecognizedImages > 0 {
                                        RexBadge(text: "OCR \(est.ocrRecognizedImages) 图", icon: "photo", color: WQTheme.amber)
                                    }
                                }
                                if est.cappedChatsCount > 0 {
                                    Text("已自动截取其中 \(est.cappedChatsCount) 个超大群最近的 \(options.messageCap.rawValue) 条消息（可在上方调整条数保护）。")
                                        .font(.caption2)
                                        .foregroundStyle(WQTheme.amber)
                                }
                                Text("预计发送约 \(est.totalChars) 字符到 \(activeModelLabel)。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .rexCard()
                        }

                        if let errorText {
                            Text(errorText)
                                .font(.caption)
                                .foregroundStyle(WQTheme.coral)
                                .rexCard()
                        }

                        Button {
                            Task { await execute() }
                        } label: {
                            HStack {
                                if running {
                                    ProgressView().tint(WQTheme.onAccent)
                                    Text(progress.isEmpty ? "正在请求 AI 模型…" : progress)
                                } else {
                                    Image(systemName: "sparkles")
                                    Text(estimate?.totalMessages == 0 ? "该时间段没有可读消息" : "开始联合分析")
                                }
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(canExecute ? WQTheme.accent : Color.secondary.opacity(0.3))
                            .foregroundStyle(canExecute ? WQTheme.onAccent : .white)
                            .clipShape(Capsule())
                        }
                        .disabled(!canExecute)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("AI 联合分析")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }.disabled(running)
                }
            }
            .task(id: "\(options.range.rawValue)-\(options.customStart.timeIntervalSince1970)-\(options.customEnd.timeIntervalSince1970)-\(options.messageCap.rawValue)-\(options.enableImageOCR)") {
                await refreshEstimate()
            }
        }
    }

    private var canExecute: Bool {
        !running && !estimating && options.hasAnyTarget && (estimate?.totalMessages ?? 0) > 0
    }

    private func refreshEstimate() async {
        estimating = true
        errorText = nil
        progress = ""
        let targetChats = chats
        let opts = options
        do {
            let est = try await Task.detached(priority: .userInitiated) {
                try Pipelines.prepareUnified(chats: targetChats, options: opts) { msg in
                    Task { @MainActor in progress = msg }
                }
            }.value
            estimate = est
        } catch {
            errorText = error.localizedDescription
        }
        estimating = false
        progress = ""
    }

    private func execute() async {
        guard let est = estimate else { return }
        running = true
        errorText = nil
        defer { running = false; progress = "" }
        do {
            let client = try DeepSeekClient.fromSettings()
            let report = await Pipelines.runUnified(
                estimate: est,
                client: client,
                autoNotifyTodos: autoNotifyTodos
            ) { msg in
                Task { @MainActor in progress = msg }
            }
            onCompleted(report)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Chat Workspace Sheet (Supports >30d History, Date Jump, Search, OCR & Rename)

private struct ChatWorkspaceSheet: View {
    let chat: ChatItem
    let onRequestRename: (ChatItem) -> Void
    let onAnalyze: (ChatItem) -> Void

    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    enum HistoryWindow: String, CaseIterable, Identifiable {
        case d14 = "14天"
        case d30 = "30天"
        case d90 = "90天"
        case d180 = "半年"
        case all = "全部"
        case pickDate = "指定日期"
        var id: String { rawValue }
    }

    @State private var tab = 0
    @State private var historyWindow: HistoryWindow = .d30
    @State private var pickedDate: Date = Calendar.current.date(byAdding: .day, value: -45, to: Date()) ?? Date()
    @State private var fetchLimit: Int = 200
    @State private var keyword = ""
    @State private var messages: [Msg] = []
    @State private var loading = true
    @State private var runningOCR = false
    @State private var error: String?
    @State private var showingQA = false

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yy-MM-dd HH:mm"
        return f
    }()

    private var chatSummaries: [SummaryRecord] {
        model.summaries.filter { $0.chatID == chat.id }
    }

    private var chatTodos: [TodoItem] {
        model.todos.filter { $0.chatID == chat.id }
    }

    private var displayedMessages: [Msg] {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return messages }
        return messages.filter {
            $0.text.localizedCaseInsensitiveContains(q) || $0.sender.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RexBackdrop()

                VStack(spacing: 0) {
                    Picker("视图", selection: $tab) {
                        Text("聊天记录").tag(0)
                        Text("总结(\(chatSummaries.count))").tag(1)
                        Text("待办(\(chatTodos.count))").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 8)

                    if tab == 0 {
                        historyToolbar
                    }

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if tab == 0 {
                                messagesSection
                            } else if tab == 1 {
                                if chatSummaries.isEmpty {
                                    Text("该会话还没有生成过总结").font(.caption).foregroundStyle(.secondary).padding()
                                } else {
                                    ForEach(chatSummaries) { rec in
                                        VStack(alignment: .leading, spacing: 8) {
                                            HStack {
                                                RexBadge(text: rec.digest?.moodTag ?? rec.windowLabel, color: WQTheme.accent)
                                                RexBadge(text: rec.windowLabel, color: WQTheme.teal)
                                                Spacer()
                                                Text(Self.fmt.string(from: rec.createdAt)).font(.caption2).foregroundStyle(.secondary)
                                            }
                                            if let d = rec.digest {
                                                Text(d.headline).font(.subheadline.weight(.bold))
                                            }
                                            MarkdownBlocksView(markdown: rec.markdown)
                                        }
                                        .rexCard()
                                    }
                                }
                            } else {
                                if chatTodos.isEmpty {
                                    Text("该会话还没有提取出待办").font(.caption).foregroundStyle(.secondary).padding()
                                } else {
                                    ForEach(chatTodos) { t in
                                        HStack {
                                            Image(systemName: t.status == .done ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(t.status == .done ? WQTheme.emerald : .secondary)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(t.title).font(.subheadline.weight(.semibold))
                                                if !t.sourceQuote.isEmpty {
                                                    Text(t.sourceQuote).font(.caption2).foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .rexCard()
                                    }
                                }
                            }
                        }
                        .padding(14)
                    }
                }
            }
            .navigationTitle(chat.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                    Button {
                        onRequestRename(chat)
                    } label: {
                        Image(systemName: "pencil.line")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task { await runManualOCR() }
                    } label: {
                        if runningOCR {
                            ProgressView()
                        } else {
                            Image(systemName: "text.viewfinder")
                        }
                    }
                    Button {
                        showingQA = true
                    } label: {
                        Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    }
                    Button("分析") { onAnalyze(chat) }
                        .fontWeight(.bold)
                }
            }
            .task(id: "\(historyWindow.rawValue)-\(pickedDate.timeIntervalSince1970)-\(fetchLimit)") {
                await loadMessages()
            }
            .sheet(isPresented: $showingQA) {
                NavigationStack {
                    QAPanelView(scope: .chat(chat), onSaveInspiration: { model.saveInspiration($0) })
                        .padding(14)
                        .navigationTitle("问「\(chat.name)」")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { showingQA = false }
                            }
                        }
                }
            }
        }
    }

    private var historyToolbar: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(HistoryWindow.allCases) { w in
                        let active = (historyWindow == w)
                        Button {
                            fetchLimit = 200
                            historyWindow = w
                        } label: {
                            Text(w.rawValue)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(active ? WQTheme.accent : WQTheme.surfaceMuted)
                                .foregroundStyle(active ? WQTheme.onAccent : .primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 15)
            }

            HStack(spacing: 10) {
                if historyWindow == .pickDate {
                    DatePicker("跳转到日期", selection: $pickedDate, in: ...Date(), displayedComponents: [.date])
                        .font(.caption)
                }
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                    TextField("在当前记录中搜索关键词…", text: $keyword)
                        .font(.caption)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.06))
                .clipShape(Capsule())
            }
            .padding(.horizontal, 15)
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder
    private var messagesSection: some View {
        if loading {
            HStack { ProgressView(); Text("正在读取历史记录…").font(.caption) }.padding()
        } else if let error {
            Text(error).font(.caption).foregroundStyle(WQTheme.coral).rexCard()
        } else if displayedMessages.isEmpty {
            Text("该时间段没有匹配消息（可切换上方 90天 / 半年 / 全部 / 指定日期）")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding()
        } else {
            if messages.count >= fetchLimit {
                Button {
                    fetchLimit += 300
                } label: {
                    HStack {
                        Image(systemName: "clock.arrow.circlepath")
                        Text("已显示最近 \(messages.count) 条 · 点击加载更早记录 (+300)")
                    }
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(WQTheme.accent.opacity(0.14))
                    .foregroundStyle(WQTheme.accent)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            ForEach(displayedMessages) { m in
                let isOCR = m.text.hasPrefix("[图片文字:")
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(m.sender)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(m.isSelf ? WQTheme.accent : .primary)
                        if isOCR {
                            RexBadge(text: "图片OCR", icon: "text.viewfinder", color: WQTheme.teal)
                        }
                        Spacer()
                        Text(Self.fmt.string(from: m.time))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(m.text)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                    if let u = m.extractedURL, let url = URL(string: u) {
                        Link(destination: url) {
                            Label(u, systemImage: "link")
                                .font(.caption2)
                                .lineLimit(1)
                        }
                    }
                }
                .rexCard(padding: 11, cornerRadius: 16)
            }
        }
    }

    private func currentDateWindow() -> (since: Date?, until: Date?) {
        switch historyWindow {
        case .d14: return (Date().addingTimeInterval(-14 * 86_400), nil)
        case .d30: return (Date().addingTimeInterval(-30 * 86_400), nil)
        case .d90: return (Date().addingTimeInterval(-90 * 86_400), nil)
        case .d180: return (Date().addingTimeInterval(-180 * 86_400), nil)
        case .all: return (nil, nil)
        case .pickDate:
            let start = Calendar.current.startOfDay(for: pickedDate)
            let end = Calendar.current.date(byAdding: .day, value: 7, to: start)
            return (start, end)
        }
    }

    private func loadMessages() async {
        loading = true
        error = nil
        let target = chat
        let (since, until) = currentDateWindow()
        let limit = fetchLimit
        do {
            let loaded = try await Task.detached(priority: .userInitiated) {
                try ChatRepo.messages(
                    for: target,
                    since: since,
                    until: until,
                    limitLatest: limit,
                    forLLM: false,
                    cacheLoaded: true
                )
            }.value
            messages = loaded
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func runManualOCR() async {
        runningOCR = true
        let target = chat
        let (since, until) = currentDateWindow()
        _ = await Task.detached(priority: .userInitiated) {
            try? Snapshot.ensureAvailable()
            return ChatRepo.enrichImagesWithOCR(for: target, since: since, until: until, maxImages: 30)
        }.value
        await loadMessages()
        runningOCR = false
    }
}

// MARK: - Full Per-Chat Custom Configuration Sheet

private struct ChatEditResult {
    let customName: String?
    let category: ChatCategory
    let customGroup: String?
    let customPrompt: String?
    let reportMode: String?
    let modelProfileID: String?
    let watched: Bool
    let pinned: Bool
    let hidden: Bool
}

private struct ChatEditSheet: View {
    let chat: ChatItem
    let availableGroups: [String]
    let onSave: (ChatEditResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var nameText: String
    @State private var category: ChatCategory
    @State private var selectedGroup: String
    @State private var newGroupText = ""
    @State private var customPrompt: String
    @State private var reportMode: String       // "" means follow global
    @State private var modelProfileID: String   // "" means follow global
    @State private var watched: Bool
    @State private var pinned: Bool
    @State private var hidden: Bool

    private let profiles: [LLMProfile] = LLMConfigStore.loadProfiles()

    private static let promptTemplates: [(label: String, text: String)] = [
        ("投研标的", "重点提取提到的股票/可转债/基金代码、仓位操作、核心逻辑与风险提示。"),
        ("AI 与工具", "重点提取分享的 AI 工具、GitHub 项目、教程步骤、提示词技巧与实测评价。"),
        ("工作项目", "重点聚焦需求结论、排期节点、分工责任人、阻塞风险与待办。"),
        ("吃瓜金句", "重点提炼最热话题脉络、神回复金句与话唠榜点评，语言轻松风趣。")
    ]

    init(chat: ChatItem, availableGroups: [String], onSave: @escaping (ChatEditResult) -> Void) {
        self.chat = chat
        self.availableGroups = availableGroups
        self.onSave = onSave
        _nameText = State(initialValue: chat.name)
        _category = State(initialValue: chat.category)
        _selectedGroup = State(initialValue: chat.customGroup ?? "")
        _customPrompt = State(initialValue: chat.customPrompt ?? "")
        _reportMode = State(initialValue: chat.reportMode ?? "")
        _modelProfileID = State(initialValue: chat.modelProfileID ?? "")
        _watched = State(initialValue: chat.watched)
        _pinned = State(initialValue: chat.pinned)
        _hidden = State(initialValue: chat.hidden)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("自定义显示名称") {
                    Text("自动识别名：\(chat.resolvedName)").font(.caption).foregroundStyle(.secondary)
                    TextField("输入自定义名称", text: $nameText)
                    Button("恢复自动识别名") { nameText = chat.resolvedName }.font(.caption)
                }

                Section("关注、分类与自定义分组") {
                    Toggle("★ 重点关注（首页置顶并缓存消息）", isOn: $watched)
                        .tint(WQTheme.accent)
                    Picker("系统分类", selection: $category) {
                        ForEach(ChatCategory.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("自定义分组", selection: $selectedGroup) {
                        Text("未分组").tag("")
                        ForEach(availableGroups, id: \.self) { g in
                            Text("📁 \(g)").tag(g)
                        }
                    }
                    TextField("或输入新分组名（保存时自动创建）", text: $newGroupText)
                    Toggle("固定在最前", isOn: $pinned)
                        .tint(WQTheme.accent)
                    Toggle("隐藏此会话", isOn: $hidden)
                }

                Section {
                    Picker("专属日报模式", selection: $reportMode) {
                        Text("跟随默认设置").tag("")
                        ForEach(ReportMode.allCases) { m in
                            Text(m.rawValue).tag(m.rawValue)
                        }
                    }

                    Picker("专属 AI 模型", selection: $modelProfileID) {
                        Text("跟随全局默认模型").tag("")
                        ForEach(profiles) { p in
                            Text("\(p.name) (\(p.model))").tag(p.id)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("专属分析提示词（每次分析此会话自动生效）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Self.promptTemplates, id: \.label) { tpl in
                                    Button(tpl.label) {
                                        customPrompt = tpl.text
                                    }
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(WQTheme.accent.opacity(0.14))
                                    .foregroundStyle(WQTheme.accent)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        TextField("例如：只总结产品评审决策与接口变更…", text: $customPrompt, axis: .vertical)
                            .lineLimit(3...6)
                    }
                } header: {
                    Text("单会话专属 AI 分析规则")
                } footer: {
                    Text("可为重要投资群、研发群、学习群单独指定不同模型、日报详略与重点提示词。")
                }
            }
            .navigationTitle("单会话自定义配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmedName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let custom = (trimmedName.isEmpty || trimmedName == chat.resolvedName) ? nil : trimmedName
                        let typedGroup = newGroupText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let finalGroup = !typedGroup.isEmpty ? typedGroup : (selectedGroup.isEmpty ? nil : selectedGroup)
                        let finalPrompt = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(ChatEditResult(
                            customName: custom,
                            category: category,
                            customGroup: finalGroup,
                            customPrompt: finalPrompt.isEmpty ? nil : finalPrompt,
                            reportMode: reportMode.isEmpty ? nil : reportMode,
                            modelProfileID: modelProfileID.isEmpty ? nil : modelProfileID,
                            watched: watched,
                            pinned: pinned,
                            hidden: hidden
                        ))
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Global Chats Tab Custom Configuration Sheet

private struct ChatsConfigSheet: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("chats_defaultScope") private var defaultScopeRaw = ChatDefaultScope.autoWatched.rawValue
    @AppStorage("chats_sortOrder") private var sortOrderRaw = ChatSortOrder.recent.rawValue
    @AppStorage("chats_showHeroCard") private var showHeroCard = true
    @AppStorage("chats_showCachedBadge") private var showCachedBadge = true
    @AppStorage("chats_showUnreadDot") private var showUnreadDot = true
    @AppStorage("chats_customGroups") private var customGroupsRaw = "投研,AI学习,核心项目"

    @AppStorage("chats_defaultRange") private var defaultRangeRaw = AnalysisRange.incremental.rawValue
    @AppStorage("chats_defaultReportMode") private var defaultReportModeRaw = ReportMode.full.rawValue
    @AppStorage("chats_defaultMessageCap") private var defaultMessageCapRaw = MessageCapOption.cap2000.rawValue
    @AppStorage("chats_defaultEnableOCR") private var defaultEnableOCR = true

    @State private var newGroupDraft = ""

    private var groupList: [String] {
        customGroupsRaw
            .components(separatedBy: CharacterSet(charactersIn: ",，\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("会话列表显示与排序") {
                    Picker("默认进入视图", selection: $defaultScopeRaw) {
                        ForEach(ChatDefaultScope.allCases) { s in
                            Text(s.rawValue).tag(s.rawValue)
                        }
                    }
                    Picker("列表排序方式", selection: $sortOrderRaw) {
                        ForEach(ChatSortOrder.allCases) { o in
                            Text(o.rawValue).tag(o.rawValue)
                        }
                    }
                    Toggle("显示顶部「近 7 日会话脉搏」卡片", isOn: $showHeroCard)
                        .tint(WQTheme.accent)
                    Toggle("卡片显示本地已缓存消息数", isOn: $showCachedBadge)
                        .tint(WQTheme.accent)
                    Toggle("卡片显示未分析新消息绿点", isOn: $showUnreadDot)
                        .tint(WQTheme.accent)
                }

                Section {
                    ForEach(groupList, id: \.self) { grp in
                        HStack {
                            Label(grp, systemImage: "folder.fill")
                                .foregroundStyle(WQTheme.accent)
                            Spacer()
                            Button(role: .destructive) {
                                removeGroup(grp)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(WQTheme.coral)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack {
                        TextField("新增自定义分组（如 家人 / 副业）", text: $newGroupDraft)
                        Button("添加") {
                            addGroup()
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(WQTheme.accent)
                        .disabled(newGroupDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("自定义会话分组")
                } footer: {
                    Text("分组会显示在「全部会话」筛选栏最前面，长按任意会话即可将其归入自定义分组。")
                }

                Section("默认 AI 分析偏好") {
                    Picker("默认时间范围", selection: $defaultRangeRaw) {
                        ForEach(AnalysisRange.allCases.filter { $0 != .custom }) { r in
                            Text(r.rawValue).tag(r.rawValue)
                        }
                    }
                    Picker("默认群日报模式", selection: $defaultReportModeRaw) {
                        ForEach(ReportMode.allCases) { m in
                            Text(m.rawValue).tag(m.rawValue)
                        }
                    }
                    Picker("默认单群条数保护", selection: $defaultMessageCapRaw) {
                        ForEach(MessageCapOption.allCases) { c in
                            Text(c.label).tag(c.rawValue)
                        }
                    }
                    Toggle("默认开启本地离线图片 OCR", isOn: $defaultEnableOCR)
                        .tint(WQTheme.accent)
                }
            }
            .navigationTitle("会话自定义配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func addGroup() {
        let trimmed = newGroupDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = groupList
        if !list.contains(trimmed) {
            list.append(trimmed)
            customGroupsRaw = list.joined(separator: ",")
        }
        newGroupDraft = ""
    }

    private func removeGroup(_ grp: String) {
        let list = groupList.filter { $0 != grp }
        customGroupsRaw = list.joined(separator: ",")
    }
}

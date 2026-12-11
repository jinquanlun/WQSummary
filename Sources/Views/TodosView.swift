import SwiftUI

struct TodosView: View {
    @EnvironmentObject var model: AppModel
    @State private var statusFilter: FilterStatus = .open
    @State private var searchText = ""
    @State private var editingTodo: TodoItem?
    @State private var showQuickSync = false

    enum FilterStatus: String, CaseIterable, Identifiable {
        case open = "待处理"
        case done = "已完成"
        case all = "全部"
        var id: String { rawValue }
    }

    private var filteredTodos: [TodoItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.todos.filter { item in
            switch statusFilter {
            case .open: guard item.status == .open else { return false }
            case .done: guard item.status == .done else { return false }
            case .all: break
            }
            if q.isEmpty { return true }
            return item.title.localizedCaseInsensitiveContains(q)
                || item.detail.localizedCaseInsensitiveContains(q)
                || item.chatName.localizedCaseInsensitiveContains(q)
        }
    }

    private var highPriorityOpenCount: Int {
        model.todos.filter { $0.status == .open && $0.priority == .high }.count
    }

    private var scheduledCount: Int {
        model.todos.filter { $0.status == .open && $0.remindAt != nil }.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RexBackdrop()

                ScrollView {
                    LazyVStack(spacing: 13) {
                        statsRow
                        filterBar

                        if filteredTodos.isEmpty {
                            emptyView
                        } else {
                            ForEach(filteredTodos) { todo in
                                RexTodoCard(
                                    todo: todo,
                                    onToggle: { model.toggleTodo(todo) },
                                    onOpen: { editingTodo = todo },
                                    onDelete: { model.deleteTodo(todo) }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 15)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("待办")
            .searchable(text: $searchText, prompt: "搜索待办、责任人或来源群")
            .toolbar {
                if !model.watchedChats.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showQuickSync = true
                        } label: {
                            Image(systemName: "sparkles")
                        }
                    }
                }
            }
            .sheet(item: $editingTodo) { todo in
                TodoDetailSheet(todo: todo,
                                onSave: { model.updateTodo($0) },
                                onDelete: { model.deleteTodo(todo) })
            }
            .sheet(isPresented: $showQuickSync) {
                UnifiedAnalysisSheet(chats: model.watchedChats) { _ in
                    model.reloadChats()
                }
            }
        }
        .onAppear { model.reloadDerivedData() }
    }

    private var statsRow: some View {
        HStack(spacing: 10) {
            StatPillCard(title: "待处理", value: "\(model.openTodoCount)", icon: "tray.full.fill", color: WQTheme.accent)
            StatPillCard(title: "高优紧急", value: "\(highPriorityOpenCount)", icon: "flame.fill", color: WQTheme.coral)
            StatPillCard(title: "通知提醒", value: "\(scheduledCount)", icon: "bell.badge.fill", color: WQTheme.amber)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ForEach(FilterStatus.allCases) { f in
                let active = (statusFilter == f)
                Button {
                    withAnimation(.snappy(duration: 0.18)) { statusFilter = f }
                } label: {
                    Text(f.rawValue)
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

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 36))
                .foregroundStyle(WQTheme.emerald)
            Text(statusFilter == .open ? "待办已全部清空" : "暂无记录")
                .font(.headline)
            Text("在「会话」页点一键分析，AI 会自动提取需要你跟进的事项。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .rexCard()
    }
}

private struct RexTodoCard: View {
    let todo: TodoItem
    let onToggle: () -> Void
    let onOpen: () -> Void
    let onDelete: () -> Void

    private static let dueFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private var prioColor: Color {
        switch todo.priority {
        case .high: return WQTheme.coral
        case .medium: return WQTheme.amber
        case .low: return .secondary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Button(action: onToggle) {
                Image(systemName: todo.status == .done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(todo.status == .done ? WQTheme.emerald : prioColor.opacity(0.88))
            }
            .buttonStyle(.plain)
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(todo.title)
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .strikethrough(todo.status == .done)
                        .foregroundStyle(todo.status == .done ? .secondary : .primary)
                    Spacer()
                    RexBadge(text: todo.priority.label, color: prioColor)
                }

                if !todo.detail.isEmpty {
                    Text(todo.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        RexBadge(text: todo.chatName, icon: "bubble.left.fill", color: WQTheme.accent)
                        if todo.owner != "我" && !todo.owner.isEmpty {
                            RexBadge(text: todo.owner, icon: "person.fill", color: .secondary)
                        }
                        if let due = todo.dueAt {
                            RexBadge(text: Self.dueFmt.string(from: due), icon: "calendar", color: WQTheme.coral)
                        }
                        if let rem = todo.remindAt {
                            RexBadge(text: Self.dueFmt.string(from: rem), icon: "bell.fill", color: WQTheme.amber)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
        }
        .rexCard(padding: 14, cornerRadius: 20)
        .contextMenu {
            Button(todo.status == .open ? "标记已完成" : "重新打开", systemImage: "checkmark.circle", action: onToggle)
            Button("编辑标题 / 查看上下文 / 设提醒", systemImage: "pencil", action: onOpen)
            Button("删除", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}

private struct TodoDetailSheet: View {
    @State var todo: TodoItem
    let onSave: (TodoItem) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var enableReminder: Bool
    @State private var remindDate: Date
    @State private var contextMessages: [Msg] = []

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    init(todo: TodoItem, onSave: @escaping (TodoItem) -> Void, onDelete: @escaping () -> Void) {
        _todo = State(initialValue: todo)
        self.onSave = onSave
        self.onDelete = onDelete
        _enableReminder = State(initialValue: todo.remindAt != nil)
        _remindDate = State(initialValue: todo.remindAt ?? todo.dueAt ?? Date().addingTimeInterval(3600))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("自定义标题与详情") {
                    TextField("待办标题", text: $todo.title)
                    TextField("补充说明", text: $todo.detail, axis: .vertical)
                        .lineLimit(2...5)
                    Picker("优先级", selection: $todo.priority) {
                        ForEach(TodoPriority.allCases, id: \.self) { p in
                            Text(p.label).tag(p)
                        }
                    }
                    TextField("责任人", text: $todo.owner)
                }

                Section("本地通知提醒") {
                    Toggle("到期推送通知", isOn: $enableReminder)
                    if enableReminder {
                        DatePicker("提醒时间", selection: $remindDate, in: Date()...)
                    }
                }

                Section("原话出处（\(todo.chatName)）") {
                    if !todo.sourceQuote.isEmpty {
                        Text("\(todo.sourceSender.isEmpty ? "" : "\(todo.sourceSender)：")\(todo.sourceQuote)")
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                    if !contextMessages.isEmpty {
                        DisclosureGroup("展开前后聊天上下文（\(contextMessages.count) 条）") {
                            ForEach(contextMessages) { m in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(m.sender) · \(Self.timeFmt.string(from: m.time))")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(m.text).font(.caption)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .font(.caption)
                    }
                }

                Section {
                    Button("删除此待办", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .navigationTitle("待办设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task {
                            var updated = todo
                            if enableReminder {
                                let nid = await NotificationManager.scheduleReminder(for: updated, at: remindDate)
                                updated.remindAt = remindDate
                                updated.notificationID = nid
                            } else {
                                NotificationManager.cancelReminder(notificationID: updated.notificationID)
                                updated.remindAt = nil
                                updated.notificationID = nil
                            }
                            onSave(updated)
                            dismiss()
                        }
                    }
                }
            }
            .task {
                if let t = todo.msgTime {
                    let msgs = LocalStore.shared.loadCachedMessages(
                        accountID: Snapshot.currentAccountKey,
                        chatID: todo.chatID,
                        since: t.addingTimeInterval(-1800),
                        until: t.addingTimeInterval(1800)
                    )
                    contextMessages = Array(msgs.prefix(15))
                }
            }
        }
    }
}

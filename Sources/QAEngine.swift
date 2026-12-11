import Foundation

// MARK: - Local Keyword Extraction (no full CJK segmentation, best-effort substrings)

enum QAKeywordExtractor {
    private static let stopwords: Set<String> = [
        "的", "了", "吗", "呢", "是", "在", "和", "与", "我", "你", "他", "她", "它",
        "们", "这", "那", "都", "也", "就", "还", "上", "下", "有", "没", "谁", "什么",
        "哪些", "最近", "关于", "一下", "请", "帮", "我们", "大家", "群里", "曾", "曾经",
        "怎么", "为什么", "多少", "几个", "一个", "可以", "能不能"
    ]

    /// Splits into contiguous letter/number runs, then generates 2-4 char n-grams for longer
    /// runs so CJK substrings (e.g. "可转债" inside a sentence with no spaces) can still match.
    static func extract(_ question: String, maxKeywords: Int = 8) -> [String] {
        let cleaned = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }

        var runs: [String] = []
        var current = ""
        for ch in cleaned {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                runs.append(current); current = ""
            }
        }
        if !current.isEmpty { runs.append(current) }

        var candidates: [String] = []
        for run in runs {
            let chars = Array(run)
            if chars.count <= 6 { candidates.append(run) }
            if chars.count >= 2 {
                for n in 2...min(4, chars.count) {
                    for start in 0...(chars.count - n) {
                        candidates.append(String(chars[start..<(start + n)]))
                    }
                }
            }
        }

        var seen: Set<String> = []
        let filtered = candidates.filter { cand in
            guard cand.count >= 2, !stopwords.contains(cand) else { return false }
            return seen.insert(cand).inserted
        }
        return Array(filtered.sorted { $0.count > $1.count }.prefix(maxKeywords))
    }
}

// MARK: - Q&A Models

struct QACitation: Identifiable, Hashable {
    let id = UUID()
    let chatName: String
    let sender: String
    let quote: String
    let time: Date?
}

struct QAAnswer {
    let text: String
    let citations: [QACitation]
    let suggestedTitle: String?
}

enum QAScope {
    case global
    case chat(ChatItem)

    var chatID: String? {
        if case .chat(let c) = self { return c.id }
        return nil
    }
}

// MARK: - Retrieval + DeepSeek Q&A

enum QAEngine {
    private static let maxContextChars = 9_000

    static func ask(question: String, scope: QAScope, chats: [ChatItem], client: DeepSeekClient) async throws -> QAAnswer {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AppError.api("问题不能为空") }
        let (context, citations) = buildContext(question: trimmed, scope: scope, chats: chats)
        guard !context.isEmpty else {
            return QAAnswer(
                text: "本地缓存里没有找到跟这个问题相关的聊天记录、总结或灵感卡片。试试换个关键词，或者先在「会话」页分析/缓存一下相关的群。",
                citations: [], suggestedTitle: nil
            )
        }

        let scopeLabel: String
        switch scope {
        case .global: scopeLabel = "全部会话"
        case .chat(let c): scopeLabel = c.name
        }

        let system = """
        你是基于用户本地微信聊天缓存的问答助手。只依据下面提供的「本地资料」回答，严禁编造资料外的事实；资料不足时要明确说资料里没有找到，不要猜测。
        回答要点：直接给结论，再给必要的细节支撑；引用资料时点出是谁说的、大致什么时候，字符串内若需要引用请用中文引号“”代替英文引号以免破坏 JSON。
        只输出一个合法 JSON 对象：{"answer":"回答正文（可用\\n换行，不要用markdown标题）","suggested_title":"如果这个回答值得存成灵感卡片，给一个<=20字的标题；否则空字符串"}
        """
        let user = "问题范围：\(scopeLabel)\n问题：\(trimmed)\n\n本地资料（按时间倒序，可能包含聊天原文、历史总结、灵感卡片）：\n\(context)"

        let dict = try await client.chatJSONObject([
            ["role": "system", "content": system],
            ["role": "user", "content": user],
        ], temperature: 0.2)

        let answerText = FlexibleJSON.string(dict["answer"]) ?? "没能生成回答，请重试。"
        let suggested = FlexibleJSON.string(dict["suggested_title"])
        return QAAnswer(text: answerText, citations: citations, suggestedTitle: suggested)
    }

    private static func buildContext(question: String, scope: QAScope, chats: [ChatItem]) -> (text: String, citations: [QACitation]) {
        let accountKey = Snapshot.currentAccountKey
        let chatNames = Dictionary(uniqueKeysWithValues: chats.map { ($0.id, $0.name) })
        let keywords = QAKeywordExtractor.extract(question)

        var lines: [String] = []
        var citations: [QACitation] = []
        var usedChars = 0

        func addLine(_ s: String, chatName: String, sender: String, time: Date?) {
            guard usedChars < maxContextChars else { return }
            lines.append(s)
            usedChars += s.count
            if citations.count < 6 {
                citations.append(QACitation(chatName: chatName, sender: sender, quote: String(s.prefix(140)), time: time))
            }
        }

        // 1. Keyword-matched raw messages from the local Tier-2 cache.
        if !keywords.isEmpty {
            let hits: [LocalStore.MessageHit]
            switch scope {
            case .global:
                hits = LocalStore.shared.searchMessages(keywords: keywords, accountID: accountKey, limit: 240)
            case .chat(let chat):
                hits = LocalStore.shared.searchMessages(keywords: keywords, accountID: accountKey, chatID: chat.id, limit: 240)
            }
            for hit in hits.sorted(by: { $0.msg.time > $1.msg.time }).prefix(120) {
                let cname = chatNames[hit.chatID] ?? "未知会话"
                addLine("[\(cname) · \(hit.msg.sender) · \(formatted(hit.msg.time))] \(hit.msg.text)",
                        chatName: cname, sender: hit.msg.sender, time: hit.msg.time)
            }
        } else if case .chat(let chat) = scope {
            // No usable keywords (generic question): fall back to this chat's recent cache.
            let recent = LocalStore.shared.loadCachedMessages(accountID: accountKey, chatID: chat.id, limitLatest: 150)
            for m in recent.sorted(by: { $0.time > $1.time }) {
                addLine("[\(chat.name) · \(m.sender) · \(formatted(m.time))] \(m.text)", chatName: chat.name, sender: m.sender, time: m.time)
            }
        }

        // 2. Relevant historical summaries (already condensed knowledge).
        let relevantSummaries = LocalStore.shared.listSummaries().filter { rec in
            if let cid = scope.chatID { return rec.chatID == cid }
            guard !keywords.isEmpty else { return false }
            let haystack = (rec.digest?.headline ?? "") + (rec.digest?.topics.map(\.detail).joined() ?? "") + rec.markdown
            return keywords.contains { haystack.localizedCaseInsensitiveContains($0) }
        }.prefix(5)
        for rec in relevantSummaries {
            let headline = rec.digest?.headline ?? String(rec.markdown.prefix(80))
            addLine("[\(rec.chatName) · 历史总结 · \(rec.windowLabel)] \(headline)", chatName: rec.chatName, sender: "历史总结", time: rec.createdAt)
        }

        // 3. Relevant saved inspiration cards.
        let relevantCards = LocalStore.shared.listInspirations().filter { card in
            if let cid = scope.chatID { return card.chatID == cid }
            guard !keywords.isEmpty else { return false }
            let haystack = card.title + card.content + card.tags.joined()
            return keywords.contains { haystack.localizedCaseInsensitiveContains($0) }
        }.prefix(5)
        for card in relevantCards {
            addLine("[\(card.chatName) · 灵感卡片] \(card.title)：\(card.content)", chatName: card.chatName, sender: "灵感卡片", time: card.msgTime ?? card.createdAt)
        }

        return (lines.joined(separator: "\n"), citations)
    }

    private static func formatted(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: d)
    }
}

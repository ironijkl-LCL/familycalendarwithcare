import SwiftUI

typealias MemberType = FamilyMember

enum FamilyMember: String, CaseIterable, Codable, Identifiable {
    case all = "全員"
    case tit = "鐵"
    case daddy = "Daddy"
    case mummy = "Mummy"
    case jolie = "Jolie"
    case pui = "蓓"
    case hei = "熹"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .all: return .purple
        case .tit: return .blue
        case .daddy: return .green
        case .mummy: return .pink
        case .jolie: return .orange
        case .pui: return .teal
        case .hei: return .indigo
        }
    }

    // 容錯解碼：如果 JSON 字串不符合任何成員，自動 fallback 為 .all（全員）
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try? container.decode(String.self)
        self = FamilyMember(rawValue: raw ?? "") ?? .all
    }
}

// MARK: - 活動 / 開支模型
struct ActivityItem: Identifiable, Codable {
    var id: String
    var title: String
    var date: String            // 起始日期 (YYYY-MM-DD)
    var endDate: String?        // 結束日期 (YYYY-MM-DD)
    var time: String?           // 時間 (HH:mm)
    var assignee: FamilyMember
    var category: String
    var isExpense: Bool
    var amount: Double
    var isPinned: Bool
    var isPrivate: Bool
    var updatedAt: Int64
    var attachment: String?
    var recurrenceId: String?
    var reminderMinutes: Int?
    var location: String = ""
    var travelMinutes: Int = 0
    var invitees: [String] = []

    init(
        id: String = UUID().uuidString,
        title: String,
        date: String,
        endDate: String? = nil,
        time: String? = nil,
        assignee: FamilyMember = .all,
        category: String = "日常",
        isExpense: Bool = false,
        amount: Double = 0.0,
        isPinned: Bool = false,
        isPrivate: Bool = false,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        attachment: String? = nil,
        recurrenceId: String? = nil,
        reminderMinutes: Int? = 15,
        location: String = "",
        travelMinutes: Int = 0,
        invitees: [String] = []
    ) {
        self.id = id
        self.title = title
        self.date = date
        self.endDate = endDate
        self.time = time
        self.assignee = assignee
        self.category = category
        self.isExpense = isExpense
        self.amount = amount
        self.isPinned = isPinned
        self.isPrivate = isPrivate
        self.updatedAt = updatedAt
        self.attachment = attachment
        self.recurrenceId = recurrenceId
        self.reminderMinutes = reminderMinutes
        self.location = location
        self.travelMinutes = travelMinutes
        self.invitees = invitees
    }
}

enum MultiDaySpanPosition {
    case single
    case start
    case middle
    case end
}

struct CalendarDay: Identifiable {
    let id: String
    let dayNumber: Int
    let dateString: String
    let isSunday: Bool
    let isSaturday: Bool
}

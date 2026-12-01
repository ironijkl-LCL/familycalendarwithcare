import Foundation

// FirebaseSyncService — 已修：REST 加 ?auth=<Firebase ID Token>
//
// 改動原因：原本用 URLSession 直接打 RTDB REST，完全冇帶登入 token，
// 靠 Rules 全開先行到。只要發佈任何要登入先可以讀寫嘅 Rules，
// Swift 同步就會即刻斷晒。
//
// 新做法（改動最細，唔使加 Firebase SDK、唔使 GoogleService-Info.plist）：
// 登入本身繼續喺 WebView 嘅 index.html 做（Firebase JS SDK），
// 登入成功之後，JS 將 Firebase ID Token 經 WKScriptMessageHandler "authToken"
// 傳俾 Swift（見 FamilyWebView.swift + index.html patch），
// 呢度將 token 記喺記憶體（唔會寫入 UserDefaults / Keychain，
// 因為 ID Token 得大約 1 小時有效期），每次 REST 請求加 ?auth=<token>。
// 冇 token 就唔出請求，唔會再有未登入嘅讀寫。
// 收到 401 / 403（token 過期），就通知 FamilyWebView 問 Web 攞新 token，
// 攞到新 token 之後自動重試一次之前因為冇 token / 過期而寫唔上嘅活動。
//
// 對外 API 完全唔變，CalendarViewModel 唔使改。
//
// v3（配合 index-v3-features.html）：讀取同寫入都保留 location / travelMinutes / invitees。
// 注意：要同 CalendarModels.swift 一齊改（見 CalendarModels-patch.md），唔可以淨係換呢個檔，
// 否則編譯唔到。未改 CalendarModels 之前，唔好換呢個檔。

class FirebaseSyncService {
    static let shared = FirebaseSyncService()

    private let host = "familycalender-a62ae-default-rtdb.firebaseio.com"
    private let cacheKey = "family_cached_activities_native"

    // 只放記憶體，唔寫入任何持久儲存。登出嗰陣 JS 會傳空 token 嚟清走佢。
    private var authToken: String?

    // 因為冇 token / token 過期而寫唔上雲端嘅活動，留低等攞到新 token 再寫，
    // 唔好靜靜哋唔見咗。
    private var pendingSyncItems: [ActivityItem] = []

    func setAuthToken(_ token: String?) {
        let cleaned = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        authToken = (cleaned?.isEmpty == true) ? nil : cleaned
        if authToken != nil {
            retryPendingSyncItems()
        }
    }

    // 俾 DifyService 等需要經後端驗證身份嘅服務用：攞而家呢個登入 session 嘅 ID Token。
    func currentAuthToken() -> String? {
        guard let token = authToken, !token.isEmpty else { return nil }
        return token
    }

    private func authedURL(path: String) -> URL? {
        guard let token = authToken, !token.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = [URLQueryItem(name: "auth", value: token)]
        return components.url
    }

    private func requestFreshToken() {
        NotificationCenter.default.post(
            name: NSNotification.Name("RequestAuthTokenRefresh"), object: nil)
    }

    private func retryPendingSyncItems() {
        guard authToken != nil, !pendingSyncItems.isEmpty else { return }
        let items = pendingSyncItems
        pendingSyncItems.removeAll()
        for item in items {
            syncActivityToCloud(item: item)
        }
    }

    func loadCachedActivities() -> [ActivityItem] {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let list = try? JSONDecoder().decode([ActivityItem].self, from: data) else {
            return []
        }
        return list
    }

    func saveCache(activities: [ActivityItem]) {
        if let data = try? JSONEncoder().encode(activities) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    func fetchActivitiesFromCloud(completion: @escaping ([ActivityItem]?) -> Void) {
        guard let url = authedURL(path: "/family_calendar_activities.json") else {
            print("⚠️ [Firebase] 未有 ID Token，唔出未登入嘅讀取請求，問 Web 攞新 token")
            requestFreshToken()
            completion(nil)
            return
        }

        URLSession.shared.dataTask(with: url) { data, response, err in
            if let http = response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                print("⚠️ [Firebase] 讀取被拒 (\(http.statusCode))，可能 token 過期，問 Web 攞新 token")
                self.requestFreshToken()
                completion(nil)
                return
            }
            guard let data = data, err == nil else {
                completion(nil)
                return
            }
            do {
                if let jsonDict = try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] {
                    var result: [ActivityItem] = []
                    for (key, dict) in jsonDict {
                        let decryptedTitle: String
                        if let titleObj = dict["title"] as? [String: Any],
                           (titleObj["is_encrypted"] as? Bool) == true,
                           let iv = titleObj["iv"] as? String,
                           let data = titleObj["data"] as? String {
                            // 網頁版舊標題（WebCrypto 密文物件），用舊 key 解
                            decryptedTitle = CryptoManager.shared.decryptLegacyObject(ivBase64: iv, dataBase64: data)
                        } else {
                            let titleRaw = dict["title"] as? String ?? "活動"
                            decryptedTitle = CryptoManager.shared.decrypt(cipherBase64: titleRaw)
                        }
                        let date = dict["date"] as? String ?? ""
                        let time = dict["time"] as? String ?? "20:00"
                        let category = dict["category"] as? String ?? "家庭"
                        let assigneeStr = dict["assignee"] as? String ?? "全員"
                        let assignee = MemberType(rawValue: assigneeStr) ?? .all
                        let isPinned = dict["isPinned"] as? Bool ?? false
                        let isPrivate = dict["isPrivate"] as? Bool ?? false
                        let isExpense = dict["isExpense"] as? Bool ?? false
                        let amount = dict["amount"] as? Double ?? 0.0
                        let updatedAt = dict["updatedAt"] as? Int64 ?? 0
                        let location = dict["location"] as? String ?? ""
                        let travelMinutes = (dict["travelMinutes"] as? NSNumber)?.intValue ?? 0
                        let invitees = dict["invitees"] as? [String] ?? []

                        result.append(ActivityItem(
                            id: key,
                            title: decryptedTitle,
                            date: date,
                            time: time,
                            assignee: assignee,
                            category: category,
                            isExpense: isExpense,
                            amount: amount,
                            isPinned: isPinned,
                            isPrivate: isPrivate,
                            updatedAt: updatedAt,
                            attachment: nil,
                            location: location,
                            travelMinutes: travelMinutes,
                            invitees: invitees
                        ))
                    }
                    completion(result)
                } else {
                    completion([])
                }
            } catch {
                completion(nil)
            }
        }.resume()
    }

    func syncActivityToCloud(item: ActivityItem) {
        guard let url = authedURL(path: "/family_calendar_activities/\(item.id).json") else {
            print("⚠️ [Firebase] 未有 ID Token，活動「\(item.title)」先留低，等攞到 token 再寫")
            if !pendingSyncItems.contains(where: { $0.id == item.id }) {
                pendingSyncItems.append(item)
            }
            requestFreshToken()
            return
        }

        let encryptedTitle = CryptoManager.shared.encrypt(text: item.title)

        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "title": encryptedTitle,
            "date": item.date,
            "time": item.time,
            "category": item.category,
            "assignee": item.assignee.rawValue,
            "isPinned": item.isPinned,
            "isPrivate": item.isPrivate,
            "isExpense": item.isExpense,
            "amount": item.amount,
            "updatedAt": item.updatedAt,
            "location": item.location,
            "travelMinutes": item.travelMinutes,
            "invitees": item.invitees
        ]

        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        URLSession.shared.dataTask(with: req) { _, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                print("⚠️ [Firebase] 寫入被拒 (\(http.statusCode))，活動「\(item.title)」留低等新 token 再寫")
                if !self.pendingSyncItems.contains(where: { $0.id == item.id }) {
                    self.pendingSyncItems.append(item)
                }
                self.requestFreshToken()
            }
        }.resume()
    }

    func deleteActivityFromCloud(id: String) {
        guard let url = authedURL(path: "/family_calendar_activities/\(id).json") else {
            print("⚠️ [Firebase] 未有 ID Token，唔出未登入嘅刪除請求")
            requestFreshToken()
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        URLSession.shared.dataTask(with: req) { _, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                print("⚠️ [Firebase] 刪除被拒 (\(http.statusCode))，問 Web 攞新 token")
                self.requestFreshToken()
            }
        }.resume()
    }
}

import Foundation

class DifyService {
    static let shared = DifyService()

    // Dify 改由後端代理：API key 只喺 Cloud Function 嗰邊（環境變數 DIFY_API_KEY），
    // 唔再寫死喺 app 入面。App 用 Firebase ID Token 驗證身份。
    private let functionURL = "https://difychat-161867987572.asia-east2.run.app"

    func sendMessage(
        query: String,
        user: String = "user_ios_client",
        conversationId: String? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard let url = URL(string: functionURL) else { return }

        guard let idToken = FirebaseSyncService.shared.currentAuthToken() else {
            // 未有 token（未登入或者過期）：問 Web 攞新 token，等下次再試。
            NotificationCenter.default.post(
                name: NSNotification.Name("RequestAuthTokenRefresh"), object: nil)
            completion(.failure(NSError(domain: "DifyService", code: -3, userInfo: [NSLocalizedDescriptionKey: "未登入，請登入後再試"])))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: Any] = [
            "query": query,
            "user": user
        ]

        if let convId = conversationId, !convId.isEmpty {
            body["conversation_id"] = convId
        }

        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            if let http = response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                completion(.failure(NSError(domain: "DifyService", code: -4, userInfo: [NSLocalizedDescriptionKey: "登入已過期，請重新登入"])))
                return
            }

            guard let data = data else {
                completion(.failure(NSError(domain: "DifyService", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data"])))
                return
            }

            do {
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let answer = json["answer"] as? String {
                    completion(.success(answer))
                } else {
                    completion(.failure(NSError(domain: "DifyService", code: -2, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON response"])))
                }
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}

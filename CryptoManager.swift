import Foundation
import CryptoKit

class CryptoManager {
    static let shared = CryptoManager()
    // 舊 key，只用嚟讀 2026-12-01 之前寫入嘅舊標題，唔再用嚟加密新嘢。
    private let salt = "FamilySaltSecured".data(using: .utf8)!
    private let passPhrase = "Lohas_Family_Vault_Passphrase_2026".data(using: .utf8)!

    private var symmetricKey: SymmetricKey?

    private init() {
        self.symmetricKey = deriveKey()
    }

    private func deriveKey() -> SymmetricKey {
        // 利用 HKDF 模擬密鑰導出
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: passPhrase),
            salt: salt,
            info: Data(),
            outputByteCount: 32
        )
    }

    func encrypt(text: String) -> String {
        // 2026-12-01 起：新活動標題寫明文，唔再加密。
        // 舊版將標題用寫死喺檔案入面嘅 passphrase 加密，任何人攞到個檔案都解得開，唔係真正加密。
        return text
    }

    func decrypt(cipherBase64: String) -> String {
        // 舊標題（Swift 寫嘅 base64 密文）：用舊 key 解；新標題係明文，解唔到就直接返原文。
        guard let key = symmetricKey, let data = Data(base64Encoded: cipherBase64) else { return cipherBase64 }
        do {
            let sealedBox = try AES.GCM.SealedBox(combined: data)
            let decryptedData = try AES.GCM.open(sealedBox, using: key)
            return String(data: decryptedData, encoding: .utf8) ?? cipherBase64
        } catch {
            return cipherBase64
        }
    }

    func decryptLegacyObject(ivBase64: String, dataBase64: String) -> String {
        // 網頁版舊標題（WebCrypto 密文物件 {is_encrypted, iv, data}）：data = 密文 + 16-byte tag。
        guard let key = symmetricKey,
              let ivData = Data(base64Encoded: ivBase64),
              let raw = Data(base64Encoded: dataBase64),
              raw.count > 16 else { return "活動" }
        do {
            let nonce = try AES.GCM.Nonce(data: ivData)
            let sealedBox = try AES.GCM.SealedBox(
                nonce: nonce,
                ciphertext: raw.dropLast(16),
                tag: raw.suffix(16)
            )
            let decryptedData = try AES.GCM.open(sealedBox, using: key)
            return String(data: decryptedData, encoding: .utf8) ?? "活動"
        } catch {
            return "活動"
        }
    }
}

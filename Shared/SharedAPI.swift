import CryptoKit
import Foundation
import Network
import Security

struct SharedDevice: Codable, Equatable {
  var id: String
  var name: String
}

struct SharedItem: Codable, Equatable, Identifiable {
  var id: String
  var deviceID: String? = nil
  var deviceName: String? = nil
  var date: Double
  var source: String
  var title: String
  var message: String
  var attention: Bool
  var read: Bool
  var pinned: Bool
  var subtitle: String? = nil
  var thread: String? = nil
  var replacement: String? = nil
  var progress: Int? = nil
  var url: String? = nil
  var question: SharedQuestion? = nil
}

/// Applies to both shared destinations and links detected in legacy messages.
/// Local macOS actions have a separate policy and never pass through this field.
enum SharedWebLink {
  static func parse(_ value: String?) -> URL? {
    guard let value, value.utf8.count <= 2048,
      value.lowercased().hasPrefix("https://") || value.lowercased().hasPrefix("http://"),
      !value.contains("\\"),
      value.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
      let parts = URLComponents(string: value),
      parts.user == nil, parts.password == nil,
      let host = parts.host, !host.isEmpty,
      let url = parts.url, let asciiHost = url.host, !asciiHost.isEmpty
    else { return nil }

    // A malformed authority can survive Foundation parsing but fail the server's
    // URL parser, blocking every later operation in the same offline batch.
    let authority = value.dropFirst((parts.scheme?.count ?? 0) + 3)
      .prefix { !"/?#".contains($0) }
    guard !authority.contains("%"), !authority.contains("@") else { return nil }
    if let colon = authority.lastIndex(of: ":"), !authority[colon...].contains("]") {
      let port = authority[authority.index(after: colon)...]
      guard !port.isEmpty, port.allSatisfy({ $0.isASCII && $0.isNumber }),
        UInt16(port) != nil else { return nil }
    }
    if asciiHost.hasPrefix("[") {
      guard asciiHost.hasSuffix("]"), IPv6Address(String(asciiHost.dropFirst().dropLast())) != nil
      else { return nil }
    } else {
      guard let last = asciiHost.split(separator: ".").last else { return nil }
      if last.allSatisfy(\.isNumber)
        || (last.lowercased().hasPrefix("0x") && last.dropFirst(2).allSatisfy(\.isHexDigit)) {
        let octets = asciiHost.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4,
          octets.allSatisfy({ part in UInt8(part).map { String($0) == part } ?? false })
        else { return nil }
      }
    }
    return url
  }
}

struct SharedSnapshot: Codable, Equatable {
  var revision: String
  var device: SharedDevice
  var items: [SharedItem]
}

struct SharedChange: Codable, Equatable {
  var opID = UUID().uuidString
  var kind: String
  var item: SharedItem? = nil
  var id: String? = nil
  var read: Bool? = nil
  var pinned: Bool? = nil
  var ifUnsaved: Bool? = nil
}

struct SharedConnection: Codable, Equatable {
  var endpoint: String
  var token: String
  var pin: String = ""
}

/// QR codes carry a short-lived invitation. Only a redeemed device token belongs in Keychain.
struct PairingInvite {
  private struct Payload: Decodable {
    let endpoint: String
    let invite: String
    let pin: String
  }

  let endpoint: String
  let pin: String
  private let client: SharedAPI

  init(scanned text: String) throws {
    guard text.utf8.count <= 4096,
      let code = try? JSONDecoder().decode(Payload.self, from: Data(text.utf8)),
      code.endpoint.hasPrefix("https://"),
      code.endpoint.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }),
      code.invite.utf8.count == 43,
      code.invite.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
    else { throw SharedAPIError("Scan a pairing code from your Cheers server.") }
    endpoint = code.endpoint
    pin = code.pin
    client = try SharedAPI(SharedConnection(endpoint: endpoint, token: code.invite, pin: pin))
  }

  func redeem() async throws -> SharedConnection {
    let token = try await client.redeemInvite()
    return SharedConnection(endpoint: endpoint, token: token, pin: pin)
  }
}

struct SharedAPIError: LocalizedError, CustomStringConvertible {
  let description: String
  init(_ message: String) { description = message }
  var errorDescription: String? { description }
}

private final class ServerTrust: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
  let pin: String
  init(_ pin: String) { self.pin = pin }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }

  func urlSession(
    _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    guard !pin.isEmpty,
      challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
    else { return completionHandler(.performDefaultHandling, nil) }
    guard let trust = challenge.protectionSpace.serverTrust,
      let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
      let cert = chain.first,
      SHA256.hash(data: SecCertificateCopyData(cert) as Data)
        .map({ String(format: "%02x", $0) }).joined() == pin
    else { return completionHandler(.cancelAuthenticationChallenge, nil) }
    completionHandler(.useCredential, URLCredential(trust: trust))
  }
}

struct SharedAPI {
  private let base: URL
  private let token: String
  private let pin: String

  init(_ connection: SharedConnection) throws {
    guard let parts = URLComponents(string: connection.endpoint),
      let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
      parts.query == nil, parts.fragment == nil, let url = parts.url,
      parts.scheme == "https"
        || (parts.scheme == "http" && connection.pin.isEmpty
          && ["localhost", "127.0.0.1", "[::1]"].contains(host))
    else { throw SharedAPIError("Enter an HTTPS server address. HTTP is limited to loopback.") }
    let digest = connection.pin.replacingOccurrences(of: ":", with: "").lowercased()
    guard connection.pin.isEmpty || (digest.count == 64 && digest.allSatisfy(\.isHexDigit))
    else { throw SharedAPIError("Use the server certificate’s SHA-256 fingerprint.") }
    guard !connection.token.isEmpty, connection.token.utf8.allSatisfy({ (33...126).contains($0) })
    else { throw SharedAPIError("Enter a device token.") }
    base = url
    token = connection.token
    pin = digest
  }

  private func request(_ url: URL, body: Data? = nil, pairing: Bool = false) async throws -> Data? {
    var request = URLRequest(url: url)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    if let body {
      request.httpMethod = "POST"
      request.httpBody = body
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.httpCookieStorage = nil
    config.timeoutIntervalForRequest = 12
    config.timeoutIntervalForResource = url.lastPathComponent == "questions" ? 5 : 30
    let session = URLSession(configuration: config, delegate: ServerTrust(pin), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let (data, response): (Data, URLResponse)
    do {
      (data, response) = try await session.data(for: request)
    } catch let failure as URLError where failure.code == .notConnectedToInternet {
      throw SharedAPIError(
        "Offline. Check your network and allow Local Network access in Privacy & Security for a LAN server."
      )
    } catch let failure as URLError
      where !pin.isEmpty && failure.code == .cancelled && !Task.isCancelled
    {
      throw SharedAPIError("Connection cancelled. Check the server certificate fingerprint.")
    }
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200: return data
    case 304 where body == nil: return nil
    case 401, 403:
      if pairing {
        throw SharedAPIError("This code has expired or was already used. Generate a new code and scan again.")
      }
      throw SharedAPIError("Access denied. Check the device token or pair again.")
    case 404 where url.lastPathComponent == "questions":
      throw SharedAPIError("Questions require Cheers server 3.4 or newer.")
    case 400 where url.lastPathComponent == "questions":
      throw SharedAPIError("Invalid question or reply. Check the length and choices.")
    case 404 where url.lastPathComponent == "invites":
      throw SharedAPIError("Pairing from a client requires a newer Cheers server.")
    case 400 where url.lastPathComponent == "invites":
      throw SharedAPIError("Use a printable device name of 1–100 characters.")
    case let code?: throw SharedAPIError("The inbox server returned HTTP \(code).")
    default: throw SharedAPIError("Unexpected response from the inbox server.")
    }
  }

  fileprivate func redeemInvite() async throws -> String {
    struct Reply: Decodable { let token: String }
    guard let data = try await request(
      base.appendingPathComponent("v1/pair"), body: Data(), pairing: true),
      let reply = try? JSONDecoder().decode(Reply.self, from: data),
      !reply.token.isEmpty, reply.token != token
    else { throw SharedAPIError("The server didn’t return a device token.") }
    return reply.token
  }

  func fetch(revision: String? = nil) async throws -> SharedSnapshot? {
    var url = base.appendingPathComponent("v1/inbox")
    url.append(queryItems: [URLQueryItem(name: "questions", value: "1")])
    if let revision { url.append(queryItems: [URLQueryItem(name: "revision", value: revision)]) }
    guard let data = try await request(url) else {
      if revision != nil { return nil }
      throw SharedAPIError("Server did not return the initial inbox.")
    }
    let snapshot = try JSONDecoder().decode(SharedSnapshot.self, from: data)
    guard !snapshot.revision.isEmpty, UUID(uuidString: snapshot.device.id) != nil,
      Set(snapshot.items.map(\.id)).count == snapshot.items.count,
      snapshot.items.allSatisfy({
        UUID(uuidString: $0.id) != nil && UUID(uuidString: $0.deviceID ?? "") != nil
          && $0.deviceName != nil && (0...253_402_300_799).contains($0.date)
          && (0...100).contains($0.progress ?? 0)
      })
    else { throw SharedAPIError("Invalid inbox snapshot.") }
    return snapshot
  }

  func send(_ changes: [SharedChange]) async throws {
    struct Confirmation: Decodable { let ok: Bool }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    let body = try encoder.encode(["changes": changes])
    guard let data = try await request(base.appendingPathComponent("v1/changes"), body: body),
      try JSONDecoder().decode(Confirmation.self, from: data).ok
    else { throw SharedAPIError("Changes were not confirmed by the server.") }
  }
}

enum PushMode: String, Codable, CaseIterable {
  case off, attention, all
}

enum PushSound: String, Codable, CaseIterable {
  case silent, system = "default"
  case bloom = "Bloom", clink = "Clink", drift = "Drift", failure = "Failure"
  case knock = "Knock", pebble = "Pebble", pop = "Pop", success = "Success"
}

struct PushSettings: Codable, Equatable {
  var mode: PushMode = .off
  var sound: PushSound = .silent
  var privatePreview = true
  var sourceSounds: [String: PushSound] = [:]
  var mutedDevices: [String] = []
  var mutedSources: [String] = []
}

extension PushSettings {
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    mode = try values.decode(PushMode.self, forKey: .mode)
    sound = try values.decode(PushSound.self, forKey: .sound)
    privatePreview = try values.decode(Bool.self, forKey: .privatePreview)
    sourceSounds = try values.decode([String: PushSound].self, forKey: .sourceSounds)
    mutedDevices = try values.decode([String].self, forKey: .mutedDevices)
    mutedSources = try values.decodeIfPresent([String].self, forKey: .mutedSources) ?? []
  }

  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(mode, forKey: .mode)
    try values.encode(sound, forKey: .sound)
    try values.encode(privatePreview, forKey: .privatePreview)
    try values.encode(sourceSounds, forKey: .sourceSounds)
    try values.encode(mutedDevices, forKey: .mutedDevices)
    // Servers predating source mutes reject unknown fields.
    if !mutedSources.isEmpty { try values.encode(mutedSources, forKey: .mutedSources) }
  }

  private enum CodingKeys: String, CodingKey {
    case mode, sound, privatePreview, sourceSounds, mutedDevices, mutedSources
  }
}

extension SharedAPI {
  func configurePush(_ settings: PushSettings, deviceToken: String?) async throws {
    struct Registration: Encodable {
      let deviceToken: String?
      let settings: PushSettings
    }
    struct Acknowledgment: Decodable { let ok: Bool }
    guard settings.mode == .off || deviceToken?.isEmpty == false else {
      throw SharedAPIError("Waiting for an Apple push notification token.")
    }
    let body = try JSONEncoder().encode(Registration(
      deviceToken: settings.mode == .off ? nil : deviceToken, settings: settings))
    guard let data = try await request(base.appendingPathComponent("v1/push"), body: body),
      try JSONDecoder().decode(Acknowledgment.self, from: data).ok
    else { throw SharedAPIError("The server didn’t confirm the notification settings.") }
  }
}

struct SharedQuestion: Codable, Equatable {
  let choices: [String]
  let expires: Double
  let answered: Bool
  let cancelled: Bool

  func status(at date: Date) -> String {
    if answered { return "Answered" }
    if cancelled { return "Cancelled" }
    return date.timeIntervalSince1970 >= expires ? "Expired" : "Reply requested"
  }

  var historyLabel: String {
    let label = status(at: .now)
    return label == "Reply requested" && !choices.isEmpty ? choices.joined(separator: " / ") : label
  }

  static func validReply(_ text: String) -> Bool {
    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && text.utf8.count <= 4096
      && !text.unicodeScalars.contains { $0.properties.generalCategory == .control }
  }
}

struct QuestionRequest: Encodable {
  let kind: String
  var id: String?
  var answer: String?
  var source: String?
  var message: String?
  var choices: [String]?
  var timeout: Int?
}

struct QuestionResult: Decodable {
  enum State: String, Decodable { case pending, answered, expired, cancelled, removed }
  let id: String
  let state: State
  let accepted: Bool?
  let answer: String?

  func requireAccepted() throws {
    guard accepted == true else { throw SharedAPIError("Question already \(state.rawValue).") }
  }
}

extension SharedAPI {
  func question(_ command: QuestionRequest) async throws -> QuestionResult {
    guard let data = try await request(
      base.appendingPathComponent("v1/questions"), body: JSONEncoder().encode(command))
    else { throw SharedAPIError("Missing question response.") }
    let result = try JSONDecoder().decode(QuestionResult.self, from: data)
    guard UUID(uuidString: result.id) != nil, command.id == nil || command.id == result.id else {
      throw SharedAPIError("Unexpected question ID.")
    }
    return result
  }
}

struct PairingCode: Equatable {
  let name: String
  let endpoint: String
  let pin: String
  let invite: String
  let expires: Double

  var qrPayload: String {
    struct Payload: Encodable {
      let endpoint: String
      let pin: String
      let invite: String
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let data = (try? encoder.encode(Payload(endpoint: endpoint, pin: pin, invite: invite))) ?? Data()
    return String(decoding: data, as: UTF8.self)
  }

  static func validDeviceName(_ name: String) -> Bool {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.count <= 100 else { return false }
    return trimmed.unicodeScalars.allSatisfy { scalar in
      scalar.properties.generalCategory != .control
        && (scalar == " " || !scalar.properties.isWhitespace)
    }
  }
}

extension SharedAPI {
  func createInvite(name: String) async throws -> PairingCode {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard PairingCode.validDeviceName(trimmed) else {
      throw SharedAPIError("Use a printable device name of 1–100 characters.")
    }
    guard base.scheme == "https" else {
      throw SharedAPIError("QR pairing requires an HTTPS server.")
    }
    struct RequestBody: Encodable { let name: String }
    struct Reply: Decodable {
      let invite: String
      let expires: Double
    }
    guard let data = try await request(
      base.appendingPathComponent("v1/invites"), body: JSONEncoder().encode(RequestBody(name: trimmed))),
      let reply = try? JSONDecoder().decode(Reply.self, from: data),
      reply.invite.utf8.count == 43,
      reply.invite.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
    else { throw SharedAPIError("The server didn’t return a valid pairing code.") }
    let endpoint = base.absoluteString.hasSuffix("/")
      ? String(base.absoluteString.dropLast()) : base.absoluteString
    return PairingCode(
      name: trimmed, endpoint: endpoint, pin: pin, invite: reply.invite, expires: reply.expires)
  }
}

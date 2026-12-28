import ArgumentParser
import Darwin
import Foundation

struct Ask: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Ask paired devices and print the first answer.")
  @Argument var message: String
  @Option var source = "Cheers"
  @Option(help: "Comma-separated choices. Omit to request a short text reply.")
  var choices: String?
  @Option(help: "Seconds to wait for an answer (1–86400).") var timeout = 300

  var labels: [String] {
    choices?.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
  }

  func validate() throws {
    guard (1...86400).contains(timeout) else { throw ValidationError("Use 1–86400 seconds.") }
    guard labels.count <= 8, Set(labels).count == labels.count,
      labels.allSatisfy({ SharedQuestion.validReply($0) && $0.utf8.count <= 80 })
    else { throw ValidationError("Supply up to eight distinct choices of 1–80 bytes each.") }
  }

  func run() throws {
    let api = try CloudSync.questionClient()
    let interrupted = DispatchSemaphore(value: 0)
    let signals = [SIGINT, SIGTERM].map { number in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler { interrupted.signal() }
      source.resume()
      return source
    }
    defer { signals.forEach { $0.cancel() } }
    let created = try CloudSync.wait {
      try await api.question(
        QuestionRequest(
          kind: "ask", source: source, message: message,
          choices: labels, timeout: timeout))
    }
    guard created.state == .pending else { throw InboxError("Expected a new question.") }
    let id = created.id
    fputs("Question \(id)\n", stderr)
    let deadline = DispatchTime.now() + .seconds(timeout)
    var warned = false
    repeat {
      if interrupted.wait(timeout: min(deadline, .now() + .milliseconds(750))) == .success {
        _ = try? CloudSync.wait { try await api.question(QuestionRequest(kind: "cancel", id: id)) }
        throw ExitCode(2)
      }
      let result: QuestionResult
      do {
        result = try CloudSync.wait {
          try await api.question(QuestionRequest(kind: "status", id: id))
        }
      } catch {
        if !warned { fputs("Waiting to reconnect. \(error.localizedDescription)\n", stderr) }
        warned = true
        continue
      }
      switch result.state {
      case .answered:
        guard let text = result.answer, SharedQuestion.validReply(text),
          labels.isEmpty || labels.contains(text)
        else { throw InboxError("Invalid answer.") }
        print(text)
        return
      case .cancelled, .removed:
        fputs("Question \(result.state.rawValue).\n", stderr)
        throw ExitCode(2)
      case .expired:
        fputs("Question timed out.\n", stderr)
        throw ExitCode(3)
      case .pending: break
      }
    } while DispatchTime.now() < deadline
    fputs("Question timed out.\n", stderr)
    throw ExitCode(3)
  }
}

struct Reply: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Answer a shared question by its Inbox UUID.")
  @Argument var id: String
  @Argument var answer: String

  func run() throws {
    try CloudSync.wait {
      try await CloudSync.questionClient().question(
        QuestionRequest(kind: "reply", id: id, answer: answer)
      )
      .requireAccepted()
    }
  }
}

struct Cancel: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Cancel a question sent by this device.")
  @Argument var id: String

  func run() throws {
    try CloudSync.wait {
      try await CloudSync.questionClient().question(QuestionRequest(kind: "cancel", id: id))
        .requireAccepted()
    }
  }
}

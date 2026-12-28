import SwiftUI

struct QuestionStatus: View {
  let question: SharedQuestion

  var body: some View {
    let deadline = Date(timeIntervalSince1970: question.expires)
    TimelineView(.explicit([min(Date.now, deadline), deadline])) { tick in
      Text(question.status(at: tick.date))
        .font(.callout.weight(.medium)).foregroundStyle(.secondary)
    }
  }
}

/// The server decides which reply won. Never queue an approval for later delivery.
struct QuestionView: View {
  let question: SharedQuestion
  let submit: (String) async throws -> QuestionResult
  @State private var draft = ""
  @State private var sending = false
  @State private var outcome: String?
  @State private var failure: String?

  var body: some View {
    let deadline = Date(timeIntervalSince1970: question.expires)
    TimelineView(.explicit([min(Date.now, deadline), deadline])) { tick in
      VStack(alignment: .leading, spacing: 10) {
        if let outcome {
          Text(outcome).fontWeight(.medium)
        } else if question.answered || question.cancelled || tick.date >= deadline {
          Text(question.status(at: tick.date)).fontWeight(.medium)
        } else {
          HStack {
            Text(
              "Reply by \(deadline.formatted(date: Calendar.current.isDateInToday(deadline) ? .omitted : .abbreviated, time: .standard))"
            )
            .font(.callout.weight(.medium))
            if sending { ProgressView().controlSize(.small) }
          }
          if question.choices.isEmpty {
            TextField("Your reply", text: $draft)
              .autocorrectionDisabled()
              .textFieldStyle(.roundedBorder)
            if draft.utf8.count > 4096 {
              Text("Shorten your reply to 4,096 bytes.").font(.caption)
            }
            action("Send reply", answer: draft).disabled(!SharedQuestion.validReply(draft))
          } else {
            ForEach(question.choices.indices, id: \.self) { index in
              let choice = question.choices[index]
              action(choice, answer: choice)
            }
          }
          if let failure {
            Text(failure).font(.callout).foregroundStyle(.secondary)
          }
        }
      }
      .disabled(sending)
    }
  }

  private func action(_ label: String, answer: String) -> some View {
    Button {
      guard !sending else { return }
      sending = true
      failure = nil
      Task { @MainActor in
        defer { sending = false }
        do {
          let result = try await submit(answer)
          outcome =
            result.accepted == true ? "Reply sent" : "Question already \(result.state.rawValue)"
          draft = ""
        } catch {
          failure = "Couldn’t confirm your reply. \(error.localizedDescription)"
        }
      }
    } label: {
      Text(verbatim: label).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 32)
        .contentShape(Rectangle())
    }
    .buttonStyle(.bordered)
    .controlSize(.large)
  }
}

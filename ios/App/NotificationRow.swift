import SwiftUI

struct NotificationRow: View {
  let item: SharedItem
  let filter: InboxFilter
  let muted: Bool
  @ScaledMetric(relativeTo: .title2) private var titleSize = Metro.Size.title

  private var origin: String {
    if case .source = filter { return item.deviceName ?? item.source }
    return item.source.isEmpty ? "Cheers" : item.source
  }

  private var hasLink: Bool {
    if SharedWebLink.parse(item.url) != nil { return true }
    guard
      [item.title, item.subtitle ?? "", item.message].contains(where: {
        $0.localizedCaseInsensitiveContains("http")
      })
    else { return false }
    return !NotificationContent(item).links.isEmpty
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 6) {
        Text(origin).font(
          .custom("HelveticaNeue-Medium", size: Metro.Size.source, relativeTo: .callout)
        )
        .foregroundStyle(item.read ? Metro.read : Metro.accent)
        if filter.category == nil, let device = item.deviceName {
          Text("· \(device)").font(
            .custom("HelveticaNeue", size: Metro.Size.device, relativeTo: .subheadline)
          )
          .layoutPriority(-1)
        }
        if item.attention && !item.read {
          SoftIcon(.softAttention, size: 17).foregroundStyle(.orange)
            .accessibilityLabel("Needs attention")
        }
        if item.pinned { SoftIcon(.softSave, size: 16).accessibilityLabel("Saved") }
        if muted { SoftIcon(.softMute, size: 17).accessibilityLabel("Source muted") }
        Spacer(minLength: 0)
        TimelineView(.periodic(from: .now, by: 60)) { context in
          Text(Self.age(item.date, at: context.date)).monospacedDigit()
        }.layoutPriority(1)
      }
      .lineLimit(1).font(.subheadline).foregroundStyle(Metro.secondary)
      .overlay(alignment: .leading) {
        if !item.read {
          Rectangle().fill(Metro.accent).frame(width: Metro.Size.marker, height: Metro.Size.marker)
            .offset(x: -16).accessibilityLabel("Unread")
        }
      }
      HStack(alignment: .firstTextBaseline, spacing: 7) {
        Text(NotificationContent.headline(item))
          .font(.custom("HelveticaNeue", fixedSize: titleSize))
          .tracking(-0.65).lineLimit(2).multilineTextAlignment(.leading)
          .foregroundStyle(item.read ? Metro.read : Metro.text)
        if hasLink {
          SoftIcon(.softLink, size: 21)
            .foregroundStyle(Metro.accent).accessibilityLabel("Link available")
        }
        Spacer(minLength: 0)
        if let progress = item.progress {
          Text("\(progress)%").font(.title3).monospacedDigit().foregroundStyle(Metro.accent)
        }
      }
      if let question = item.question { QuestionStatus(question: question) }
      if let progress = item.progress {
        ProgressView(value: Double(progress), total: 100).tint(Metro.accent)
          .padding(.top, 6).accessibilityHidden(true)
      }
    }
    .padding(.horizontal, Metro.Size.inset).padding(.vertical, Metro.Size.rowPadding)
    .contentShape(Rectangle()).accessibilityElement(children: .combine)
  }

  static func age(_ timestamp: Double, at date: Date) -> String {
    let seconds = max(0, date.timeIntervalSince1970 - timestamp)
    switch seconds {
    case ..<60: return "now"
    case ..<3600: return "\(Int(seconds / 60))m"
    case ..<86400: return "\(Int(seconds / 3600))h"
    case ..<31_536_000: return "\(Int(seconds / 86400))d"
    default:
      return Date(timeIntervalSince1970: timestamp).formatted(date: .abbreviated, time: .omitted)
    }
  }
}

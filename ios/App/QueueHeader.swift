import SwiftUI

struct QueueHeader<More: View>: View {
  let filter: InboxFilter
  let count: Int
  let pending: Int
  let choosing: Bool
  let toggle: () -> Void
  let clear: () -> Void
  @ViewBuilder let more: () -> More
  @ScaledMetric(relativeTo: .largeTitle) private var size = Metro.Size.heading

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 12) {
        Text("CHEERS").tracking(2).font(.system(size: Metro.Size.caption, weight: .semibold))
        if let category = filter.category {
          Text("/").foregroundStyle(Metro.secondary)
          Text(category.uppercased()).font(.caption.weight(.medium)).tracking(1.7)
            .foregroundStyle(Metro.accent)
        }
        // A read receipt must never insert a row above the item being opened.
        Spacer(minLength: 0)
        if pending > 0 {
          Text("\(pending) pending").font(.system(size: 12)).foregroundStyle(Metro.secondary)
            .layoutPriority(-1)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
      .lineLimit(1)
      .padding(.trailing, Metro.Size.hitTarget)
      .overlay(alignment: .trailing) { more().padding(.trailing, -10) }

      HStack(spacing: 4) {
        Button(action: toggle) {
          HStack(alignment: .top, spacing: 7) {
            Text(filter.title)
              .font(.custom("HelveticaNeue-Light", fixedSize: size))
              .tracking(-size * 0.05).lineLimit(1).minimumScaleFactor(0.55)
              .contentTransition(.opacity)
            HStack(spacing: 5) {
              Text(count.formatted()).font(.system(size: Metro.Size.count, weight: .light))
                .monospacedDigit().contentTransition(.numericText())
              Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                .rotationEffect(choosing ? .degrees(180) : .zero)
            }
            .foregroundStyle(Metro.accent).fixedSize().padding(.top, 4)
          }
          .frame(minHeight: Metro.Size.headingLine)
          .contentShape(Rectangle())
        }
        .accessibilityLabel(filter.title)
        .accessibilityValue(count == 1 ? "1 notification" : "\(count) notifications")
        .accessibilityHint(choosing ? "Closes filters" : "Filter by device or source")
        .accessibilityIdentifier("queue.filter")
        Spacer(minLength: 0)
        if filter != .all {
          Button(action: clear) {
            Image(systemName: "xmark.circle").font(.system(size: 27, weight: .light))
              .foregroundStyle(Metro.accent)
              .frame(width: Metro.Size.hitTarget, height: Metro.Size.hitTarget)
          }
          .accessibilityLabel("Clear filter").padding(.trailing, -12)
        }
      }
    }
    .buttonStyle(MetroPressStyle(inset: 4, compact: true))
    .foregroundStyle(Metro.text)
    .padding(.horizontal, Metro.Size.inset).padding(.top, 12).padding(.bottom, 4)
  }
}

struct FilterChooser: View {
  let choices: FilterChoices
  let selected: InboxFilter
  let choose: (InboxFilter) -> Void

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        option(choices.all, title: "All notifications")
        Divider().padding(.bottom, 4)
        group("Devices", choices.devices)
        group("Sources", choices.sources)
      }.padding(.horizontal, Metro.Size.inset)
    }
    .accessibilityAction(.escape) { choose(selected) }
  }

  @ViewBuilder private func group(_ title: String, _ items: [FilterChoices.Choice]) -> some View {
    if !items.isEmpty {
      Text(title.uppercased()).font(.footnote.weight(.semibold)).tracking(2)
        .foregroundStyle(Metro.accent).padding(.top, 19).padding(.bottom, 6)
        .accessibilityAddTraits(.isHeader)
      ForEach(items) { option($0) }
    }
  }

  private func option(_ choice: FilterChoices.Choice, title: String? = nil) -> some View {
    let active = choice.id == selected
    return Button {
      choose(choice.id)
    } label: {
      HStack(spacing: 10) {
        Text(title ?? choice.id.title)
          .font(.custom("HelveticaNeue", size: Metro.Size.choice, relativeTo: .title2))
          .tracking(-0.55).multilineTextAlignment(.leading)
        if active { Image(systemName: "checkmark").font(.body) }
        Spacer()
        Text(choice.count.formatted()).font(.callout).monospacedDigit()
          .foregroundStyle(active ? Metro.accent : Metro.secondary)
      }.frame(minHeight: 50).contentShape(Rectangle())
    }
    .buttonStyle(MetroPressStyle(inset: Metro.Size.inset)).foregroundStyle(
      active ? Metro.accent : Metro.text
    )
    .accessibilityAddTraits(active ? .isSelected : [])
  }
}

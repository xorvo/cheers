import SwiftUI

/// Scale inline template artwork with the surrounding queue text.
struct SoftIcon: View {
  private let name: ImageResource
  @ScaledMetric private var size: CGFloat

  init(_ name: ImageResource, size: CGFloat) {
    self.name = name
    _size = ScaledMetric(wrappedValue: size)
  }

  var body: some View {
    Image(name).resizable().scaledToFit().frame(width: size, height: size)
  }
}

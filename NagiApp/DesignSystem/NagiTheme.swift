import SwiftUI

enum NagiTheme {
  static let mint = Color(red: 0.24, green: 0.78, blue: 0.70)
  static let sky = Color(red: 0.35, green: 0.58, blue: 0.96)
  static let lavender = Color(red: 0.55, green: 0.43, blue: 0.91)
  static let midnight = Color(red: 0.055, green: 0.075, blue: 0.14)

  static let sleepGradient = LinearGradient(
    colors: [sky, lavender, mint],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
  )
}

struct NagiScreenBackground: View {
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    ZStack {
      Color(uiColor: .systemGroupedBackground)
      Circle()
        .fill(NagiTheme.lavender.opacity(colorScheme == .dark ? 0.16 : 0.09))
        .frame(width: 340, height: 340)
        .blur(radius: 70)
        .offset(x: 150, y: -300)
      Circle()
        .fill(NagiTheme.mint.opacity(colorScheme == .dark ? 0.11 : 0.08))
        .frame(width: 280, height: 280)
        .blur(radius: 80)
        .offset(x: -170, y: 300)
    }
    .ignoresSafeArea()
    .accessibilityHidden(true)
  }
}

struct NagiCardModifier: ViewModifier {
  func body(content: Content) -> some View {
    content
      .padding(18)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
          .stroke(.white.opacity(0.08), lineWidth: 1)
      }
  }
}

extension View {
  func nagiCard() -> some View {
    modifier(NagiCardModifier())
  }
}

struct PrimaryActionButton: View {
  let title: LocalizedStringKey
  var systemImage: String? = nil
  var isLoading = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        if isLoading {
          ProgressView().tint(.white)
        } else if let systemImage {
          Image(systemName: systemImage)
        }
        Text(title)
          .fontWeight(.semibold)
      }
      .frame(maxWidth: .infinity)
      .frame(height: 54)
    }
    .buttonStyle(.plain)
    .foregroundStyle(.white)
    .background(NagiTheme.sleepGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    .shadow(color: NagiTheme.lavender.opacity(0.24), radius: 18, y: 8)
    .disabled(isLoading)
    .accessibilityAddTraits(.isButton)
  }
}

struct StatusPill: View {
  let title: String
  let systemImage: String
  let tint: Color

  var body: some View {
    Label(title, systemImage: systemImage)
      .font(.caption.weight(.semibold))
      .foregroundStyle(tint)
      .padding(.horizontal, 11)
      .padding(.vertical, 7)
      .background(tint.opacity(0.12), in: Capsule())
  }
}

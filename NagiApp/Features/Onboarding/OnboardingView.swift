import SwiftUI

struct OnboardingView: View {
  @Environment(AppModel.self) private var model
  @State private var page = 0
  @State private var isRequesting = false

  var body: some View {
    ZStack {
      NagiScreenBackground()

      VStack(spacing: 18) {
        TabView(selection: $page) {
          welcomePage.tag(0)
          howItWorksPage.tag(1)
          privacyPage.tag(2)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))

        pageIndicator

        if page < 2 {
          PrimaryActionButton(title: "onboarding.next", systemImage: "arrow.right") {
            withAnimation(.snappy) { page += 1 }
          }
        } else {
          PrimaryActionButton(
            title: "onboarding.enable",
            systemImage: "heart.text.square.fill",
            isLoading: isRequesting
          ) {
            isRequesting = true
            Task {
              await model.finishOnboardingAndRequestAccess()
              isRequesting = false
            }
          }

          Button("onboarding.later") {
            model.finishOnboardingWithoutAccess()
          }
          .font(.footnote.weight(.medium))
          .foregroundStyle(.secondary)
          .padding(.vertical, 5)
        }
      }
      .padding(.horizontal, 24)
      .padding(.bottom, 18)
    }
  }

  private var welcomePage: some View {
    ScrollView {
      VStack(spacing: 26) {
        ZStack {
          Circle()
            .fill(NagiTheme.sleepGradient)
            .frame(width: 136, height: 136)
            .shadow(color: NagiTheme.lavender.opacity(0.32), radius: 30, y: 14)
          Image(systemName: "moon.stars.fill")
            .font(.system(size: 56, weight: .medium))
            .foregroundStyle(.white)
            .symbolEffect(.breathe, options: .repeating)
        }

        VStack(spacing: 12) {
          Text("Nagi")
            .font(.system(size: 42, weight: .bold, design: .rounded))
          Text("onboarding.welcome_title")
            .font(.title2.bold())
            .multilineTextAlignment(.center)
          Text("onboarding.welcome_body")
            .font(.body)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
        }
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 32)
    }
    .scrollIndicators(.hidden)
  }

  private var howItWorksPage: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Text("onboarding.how_title")
          .font(.largeTitle.bold())
        Text("onboarding.how_body")
          .foregroundStyle(.secondary)

        VStack(spacing: 14) {
          OnboardingStep(
            number: "1",
            icon: "applewatch",
            title: "onboarding.step1_title",
            detail: "onboarding.step1_body"
          )
          OnboardingStep(
            number: "2",
            icon: "waveform.path.ecg",
            title: "onboarding.step2_title",
            detail: "onboarding.step2_body"
          )
          OnboardingStep(
            number: "3",
            icon: "bell.and.waves.left.and.right.fill",
            title: "onboarding.step3_title",
            detail: "onboarding.step3_body"
          )
        }
      }
      .padding(.vertical, 24)
    }
    .scrollIndicators(.hidden)
  }

  private var privacyPage: some View {
    ScrollView {
      VStack(spacing: 24) {
        Image(systemName: "lock.shield.fill")
          .font(.system(size: 66))
          .foregroundStyle(NagiTheme.sleepGradient)
        Text("onboarding.privacy_title")
          .font(.largeTitle.bold())
          .multilineTextAlignment(.center)
        Text("onboarding.privacy_body")
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .lineSpacing(4)

        VStack(alignment: .leading, spacing: 14) {
          PrivacyPoint(icon: "heart.fill", text: "onboarding.privacy_health")
          PrivacyPoint(icon: "iphone.and.arrow.forward", text: "onboarding.privacy_local")
          PrivacyPoint(icon: "hand.raised.fill", text: "onboarding.privacy_control")
        }
        .nagiCard()
      }
      .padding(.vertical, 24)
    }
    .scrollIndicators(.hidden)
  }

  private var pageIndicator: some View {
    HStack(spacing: 7) {
      ForEach(0..<3, id: \.self) { index in
        Capsule()
          .fill(index == page ? NagiTheme.mint : Color.secondary.opacity(0.2))
          .frame(width: index == page ? 24 : 7, height: 7)
      }
    }
    .animation(.snappy, value: page)
    .accessibilityHidden(true)
  }
}

private struct OnboardingStep: View {
  let number: String
  let icon: String
  let title: LocalizedStringKey
  let detail: LocalizedStringKey

  var body: some View {
    HStack(alignment: .top, spacing: 15) {
      ZStack {
        Circle().fill(NagiTheme.mint.opacity(0.14))
        Image(systemName: icon)
          .foregroundStyle(NagiTheme.mint)
      }
      .frame(width: 46, height: 46)
      .overlay(alignment: .topLeading) {
        Text(number)
          .font(.caption2.bold())
          .foregroundStyle(.white)
          .frame(width: 18, height: 18)
          .background(NagiTheme.lavender, in: Circle())
          .offset(x: -3, y: -3)
      }

      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline)
        Text(detail)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .nagiCard()
  }
}

private struct PrivacyPoint: View {
  let icon: String
  let text: LocalizedStringKey

  var body: some View {
    Label {
      Text(text).font(.subheadline)
    } icon: {
      Image(systemName: icon)
        .foregroundStyle(NagiTheme.mint)
        .frame(width: 24)
    }
  }
}

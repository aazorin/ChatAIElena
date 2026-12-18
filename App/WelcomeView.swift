import SwiftUI

struct Emblem: View {
    var body: some View {
        ZStack {
            ForEach(0..<8) { i in
                Capsule()
                    .fill(LinearGradient(colors: [.cyan, .indigo, .purple], startPoint: .top, endPoint: .bottom))
                    .frame(width: 22, height: 49)
                    .offset(y: -16)
                    .rotationEffect(.degrees(Double(i) * 45))
                    .opacity(0.76)
            }
            Image(systemName: "sparkle")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 82, height: 82)
        .accessibilityHidden(true)
    }
}

struct WelcomeView: View {
    let choose: (String) -> Void

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 30) {
                    VStack(spacing: 16) {
                        Emblem()
                            .background(Circle().fill(.indigo.opacity(0.16)).blur(radius: 28))
                        Text("С чего начнём?")
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                    }
                    VStack(spacing: 10) {
                        suggestion("Объясни простыми словами", "lightbulb", .orange,
                                   "Объясни простыми словами, почему небо голубое.")
                        suggestion("Помоги написать письмо", "envelope", .indigo,
                                   "Помоги написать короткое письмо с благодарностью коллеге.")
                        suggestion("Придумай план на выходные", "map", .teal,
                                   "Придумай план на выходные в городе с небольшим бюджетом.")
                    }
                    .frame(maxWidth: 420)
                }
                .padding(22)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func suggestion(_ title: String, _ icon: String, _ color: Color, _ prompt: String) -> some View {
        Button {
            choose(prompt)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(color).frame(width: 21)
                Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.left").foregroundStyle(.secondary).font(.caption.bold())
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
    }
}

#if os(iOS)
import SwiftUI

struct DigestPromptCard: View {
    let onAccept: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sun.max")
                .font(.title3)
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("Want a heads-up every morning?", tableName: "Notifications")
                    .font(.subheadline.weight(.semibold))
                Text("A short summary of what is planned for today.", tableName: "Notifications")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                Button(action: onAccept) { Text("Yes, notify me", tableName: "Notifications") }
                    .accessibilityIdentifier("digestCardAccept")
            }
            .buttonStyle(.borderless)
            Spacer()
            Button(action: onDismiss) { Label { Text("Dismiss", tableName: "Notifications") } icon: { Image(systemName: "xmark") } }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityIdentifier("digestCardDismiss")
        }
        .padding(14)
        .background(Palette.surface, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("digestCard")
    }
}
#endif

import SwiftUI

struct PlaylistSearchPill: View {
    @Binding var isEditing: Bool
    @Binding var query: String
    let matchCount: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if !self.isEditing, self.query.isEmpty {
                Button { self.isEditing = true } label: {
                    Label(String(localized: "Find in playlist"), systemImage: "magnifyingglass")
                        .labelStyle(.iconOnly)
                }
                .artworkButton()
                .controlSize(.large)
                .help(String(localized: "Find in playlist"))
                .accessibilityIdentifier(AccessibilityID.Playlist.searchButton)
            } else {
                self.pill
            }
        }
        .animation(self.reduceMotion ? nil : AppAnimation.quick, value: self.isEditing)
    }

    private var pill: some View {
        HStack(spacing: 8) {
            if self.isEditing {
                self.icon
                TextField(String(localized: "Find in playlist"), text: self.$query)
                    .textFieldStyle(.plain)
                    .focused(self.$focused)
                    .onAppear { self.focused = true }
                    .onSubmit { self.finishEditing() }
                    .onExitCommand(perform: self.clear)
                    .onChange(of: self.focused) { _, focused in
                        if !focused { self.finishEditing() }
                    }
                    .accessibilityIdentifier(AccessibilityID.Playlist.searchField)
            } else {
                self.editButton
            }
            Button(action: self.clear) {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.artworkSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Clear search"))
            .help(String(localized: "Clear search"))
        }
        .padding(.horizontal, 11)
        .frame(minWidth: self.isEditing ? 132 : nil, idealWidth: self.isEditing ? 240 : nil, maxWidth: self.isEditing ? 240 : 164)
        .fixedSize(horizontal: !self.isEditing, vertical: false)
        .frame(height: 28)
        .background(.primary.opacity(0.08), in: .capsule)
        .compatGlass(in: .capsule)
        .overlay {
            Capsule(style: .circular)
                .strokeBorder(.tint.opacity(self.focused ? 0.65 : 0), lineWidth: 1.5)
                .allowsHitTesting(false)
        }
    }

    private var editButton: some View {
        Button { self.isEditing = true } label: {
            HStack(spacing: 6) {
                self.icon
                Text(self.query)
                    .lineLimit(1)
                    .foregroundStyle(.artwork(.primary, else: self.colorScheme == .dark ? .white : .black))
                if let matchCount {
                    Text(verbatim: "· \(matchCount.formatted())")
                        .foregroundStyle(.artworkSecondary)
                        .monospacedDigit()
                        .fixedSize()
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Edit search"))
        .accessibilityValue([self.query, self.matchCount?.formatted()].compactMap(\.self).joined(separator: ", "))
    }

    private var icon: some View {
        Image(systemName: "magnifyingglass").foregroundStyle(.artworkSecondary).accessibilityHidden(true)
    }

    private func finishEditing() {
        self.query = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isEditing = false
    }

    private func clear() {
        self.query = ""
        self.isEditing = false
    }
}

import SwiftUI

struct ExtensionPermissionReviewView: View {
    let review: ExtensionPermissionReview
    let isApproving: Bool
    let cancel: () -> Void
    let approve: () -> Void
    @State private var showTechnicalDetails: Bool

    init(review: ExtensionPermissionReview, isApproving: Bool, cancel: @escaping () -> Void, approve: @escaping () -> Void) {
        (self.review, self.isApproving, self.cancel, self.approve) = (review, isApproving, cancel, approve)
        self._showTechnicalDetails = State(initialValue: ExtensionPermissions.containsUndescribedPermission(review.permissions.permissions))
    }

    private var permissions: ExtensionPermissions {
        self.review.permissions
    }

    private var accessRows: [ExtensionAccessDescription] {
        let requested = self.permissions.permissions
        var rows = requested.contains("cookies") ? [ExtensionPermissions.accessDescription(for: "cookies")].compactMap(\.self) : []
        if !self.permissions.websitePatterns.isEmpty {
            let websites = Set(self.permissions.websitePatterns.map { ExtensionPermissions.websiteName(for: $0) }).sorted()
            rows.append(ExtensionAccessDescription(symbol: "globe", title: String(localized: "Read and change pages"), detail: websites.joined(separator: "\n")))
        }
        rows += ExtensionPermissions.describedPermissions(in: requested).compactMap { ExtensionPermissions.accessDescription(for: $0) }
        if ExtensionPermissions.containsUndescribedPermission(requested) {
            rows.append(ExtensionAccessDescription(symbol: "exclamationmark.triangle", title: String(localized: "Other access requested"), detail: String(localized: "Kaset can’t explain this request. Check Technical details before turning it on.")))
        }
        if rows.isEmpty {
            rows.append(ExtensionAccessDescription(symbol: "doc", title: String(localized: "No extra access requested"), detail: String(localized: "No webpage or sign-in access has been requested.")))
        }
        return rows
    }

    var body: some View {
        VStack(spacing: 0) {
            self.header
            ViewThatFits(in: .vertical) {
                self.reviewContent.fixedSize(horizontal: false, vertical: true)
                ScrollView { self.reviewContent }.scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            Divider()
            self.footer
        }
        .frame(width: 480, height: 540)
        .interactiveDismissDisabled(self.isApproving)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "puzzlepiece.extension.fill").font(.system(size: 26, weight: .medium)).symbolRenderingMode(.hierarchical).foregroundStyle(.tint)
                .frame(width: 52, height: 52)
                .background(Color.accentColor.opacity(0.1), in: .rect(cornerRadius: 14))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(self.review.updateVersion == nil ? String(localized: "Turn on this extension?") : String(localized: "Update this extension?")).font(.title3.weight(.semibold))
                Text(verbatim: [self.review.name, self.review.updateVersion].compactMap(\.self).joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2).help(self.review.name)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
    }

    private var reviewContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "When turned on, it can:")).font(.subheadline).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 18) {
                ForEach(self.accessRows, id: \.title, content: self.accessRow)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5) }
            Text(self.permissions.requestsPageAccess
                ? String(localized: "It could read and share information shown while you’re signed in. Only turn it on if you trust it.")
                : String(localized: "An extension can share the information it can access. Only turn it on if you trust it."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            DisclosureGroup(isExpanded: self.$showTechnicalDetails) { self.technicalDetails } label: {
                Text(String(localized: "Technical details")).font(.callout)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accessRow(_ row: ExtensionAccessDescription) -> some View {
        let isSensitive = row.symbol == "exclamationmark.triangle" || row == ExtensionPermissions.accessDescription(for: "cookies")
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: row.symbol).foregroundStyle(isSensitive ? Color.orange : Color.secondary).frame(width: 20, height: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: row.title).font(.callout.weight(.medium))
                Text(verbatim: row.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var technicalDetails: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !self.permissions.websitePatterns.isEmpty {
                Text(String(localized: "Read and change pages on these websites:")).font(.caption.weight(.semibold))
                ForEach(self.permissions.websitePatterns, id: \.self) { Text(verbatim: $0).font(.system(.caption, design: .monospaced)).fixedSize(horizontal: false, vertical: true) }
            }
            if !self.permissions.permissions.isEmpty {
                Text(String(localized: "Required API permissions:")).font(.caption.weight(.semibold))
                Text(verbatim: self.permissions.permissions.joined(separator: ", ")).font(.system(.caption, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
            }
            Text(String(localized: "Optional permissions are not granted. Changes to required access need another review.")).font(.caption).foregroundStyle(.secondary)
        }
        .textSelection(.enabled)
        .padding(.top, 10)
    }

    private var approveTitle: String {
        switch (self.review.updateVersion == nil, self.isApproving) {
        case (true, true): String(localized: "Turning On…")
        case (true, false): String(localized: "Turn On")
        case (false, true): String(localized: "Updating…")
        case (false, false): String(localized: "Update")
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Takes effect after restarting Kaset.")).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Spacer()
                Button(String(localized: "Not Now"), action: self.cancel).buttonStyle(.bordered).keyboardShortcut(.cancelAction)
                Button(action: self.approve) {
                    ProgressLabel(isWorking: self.isApproving, title: self.approveTitle)
                }
                .compatGlassProminentButton()
            }
            .controlSize(.large)
            .buttonBorderShape(.capsule)
            .disabled(self.isApproving)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }
}

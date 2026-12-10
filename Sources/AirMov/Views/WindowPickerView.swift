import AirMovKit
import AppKit
import ScreenCaptureKit
import SwiftUI

struct WindowCandidate: Identifiable, Hashable {
    let id: CGWindowID
    let title: String
    let appName: String
    let bundleID: String
    let icon: NSImage?
    let size: CGSize

    static func == (lhs: WindowCandidate, rhs: WindowCandidate) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var subtitle: String {
        let dimensions = "\(Int(size.width)) × \(Int(size.height))"
        return "\(appName) · \(dimensions)"
    }
}

struct WindowPickerView: View {
    @EnvironmentObject private var app: AppCoordinator
    @State private var search = ""
    @State private var selection: CGWindowID?
    @FocusState private var searchFocused: Bool

    private var filtered: [WindowCandidate] {
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return app.windowCandidates }
        let needle = search.lowercased()
        return app.windowCandidates.filter {
            $0.title.lowercased().contains(needle) || $0.appName.lowercased().contains(needle)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t(.pickerTitle))
                    .font(.system(size: 14, weight: .semibold))
                Text(L10n.t(.pickerSubtitle))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 11))
                TextField(L10n.t(.pickerSearch), text: $search)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                if !search.isEmpty {
                    Button {
                        search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color.primary.opacity(0.08))
            )
            .padding(.horizontal, 18)

            Group {
                if app.isLoadingWindows {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(L10n.t(.pickerLoading))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "macwindow.badge.plus")
                            .font(.system(size: 24))
                            .foregroundStyle(.tertiary)
                        Text(L10n.t(.pickerEmpty))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(filtered) { candidate in
                                WindowRow(
                                    candidate: candidate,
                                    isSelected: selection == candidate.id
                                ) {
                                    selection = candidate.id
                                } onDoubleTap: {
                                    app.startWindowRecording(candidate)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HairlineDivider()

            HStack {
                Text(String(format: L10n.t(.pickerWindowCount), app.windowCandidates.count))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(L10n.t(.cancel)) {
                    app.closeWindowPicker()
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.t(.pickerRecordButton)) {
                    if let selection, let candidate = app.windowCandidates.first(where: { $0.id == selection }) {
                        app.startWindowRecording(candidate)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 620, height: 470)
        .onAppear {
            searchFocused = true
            if selection == nil { selection = filtered.first?.id }
        }
        .onChange(of: app.windowCandidates) { _, newValue in
            if selection == nil { selection = newValue.first?.id }
        }
    }
}

private struct WindowRow: View {
    let candidate: WindowCandidate
    let isSelected: Bool
    let onTap: () -> Void
    let onDoubleTap: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon = candidate.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "macwindow")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(candidate.title.isEmpty ? candidate.appName : candidate.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(candidate.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .font(.system(size: 12))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : (hovering ? Color.primary.opacity(0.06) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            onTap()
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                onDoubleTap()
            }
        )
    }
}

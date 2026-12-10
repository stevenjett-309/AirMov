import AirMovKit
import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppCoordinator

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $app.settingsTab) {
                Text(L10n.t(.settingsGeneral)).tag(SettingsTab.general)
                Text(L10n.t(.settingsCapture)).tag(SettingsTab.capture)
                Text(L10n.t(.settingsPermissions)).tag(SettingsTab.permissions)
                Text(L10n.t(.settingsHotkey)).tag(SettingsTab.hotkey)
                Text(L10n.t(.about)).tag(SettingsTab.about)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 430)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider()

            Group {
                switch app.settingsTab {
                case .general: GeneralSettingsView()
                case .capture: CaptureSettingsView()
                case .permissions: PermissionsSettingsView()
                case .hotkey: HotKeySettingsView()
                case .about: AboutSettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 540, height: 372)
        // Re-render everything when the language changes.
        .id(app.languageToken)
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    var body: some View {
        Form {
            Section {
                LabeledContent(L10n.t(.settingsSaveLocation)) {
                    HStack(spacing: 6) {
                        Text(settings.saveDirectory.path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: 230, alignment: .trailing)
                        Button(L10n.t(.choose)) {
                            app.chooseSaveDirectory()
                        }
                    }
                }
                Picker(L10n.t(.settingsCountdown), selection: $settings.countdown) {
                    Text(L10n.t(.timerNone)).tag(0)
                    Text(String(format: L10n.t(.timerSeconds), 3)).tag(3)
                    Text(String(format: L10n.t(.timerSeconds), 5)).tag(5)
                    Text(String(format: L10n.t(.timerSeconds), 10)).tag(10)
                }
            }

            Section {
                Toggle(L10n.t(.settingsShowThumbnail), isOn: $settings.showThumbnail)
                Toggle(L10n.t(.settingsRevealAfterStop), isOn: $settings.revealAfterStop)
                Toggle(L10n.t(.settingsLaunchAtLogin), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        do {
                            try LaunchAtLogin.set(newValue)
                            app.setLaunchAtLogin(newValue)
                        } catch {
                            launchAtLogin = !newValue
                            launchError = error.localizedDescription
                            app.presentError(error)
                        }
                    }
            }

            Section {
                Picker(L10n.t(.settingsLanguage), selection: Binding(
                    get: { settings.language },
                    set: { newValue in
                        settings.language = newValue
                        app.languageDidChange()
                    }
                )) {
                    Text(L10n.t(.settingsLanguageSystem)).tag(Optional<L10n.Language>.none)
                    Text(L10n.t(.settingsLanguageChinese)).tag(Optional(L10n.Language.chinese))
                    Text(L10n.t(.settingsLanguageEnglish)).tag(Optional(L10n.Language.english))
                }
            } footer: {
                if let launchError {
                    Text(launchError).foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }
}

// MARK: - Capture

struct CaptureSettingsView: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle(L10n.t(.settingsSystemAudio), isOn: $settings.captureSystemAudio)
                Toggle(L10n.t(.settingsMicrophone), isOn: $settings.captureMicrophone)
                Picker(L10n.t(.settingsMicDevice), selection: $settings.microphoneDeviceID) {
                    Text(L10n.t(.microphoneSystemDefault)).tag(Optional<String>.none)
                    ForEach(settings.microphoneDevices) { device in
                        Text(device.name).tag(Optional(device.id))
                    }
                }
                .disabled(!settings.captureMicrophone)
            } footer: {
                Text(L10n.t(.warnDRMAudio))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                Picker(L10n.t(.settingsFrameRate), selection: $settings.frameRate) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                Picker(L10n.t(.settingsResolution), selection: $settings.resolution) {
                    ForEach(ResolutionChoice.allCases, id: \.self) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
                Picker(L10n.t(.settingsCodec), selection: $settings.codec) {
                    ForEach(VideoCodecChoice.allCases, id: \.self) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
            } footer: {
                Text(L10n.t(.settingsCodecHint))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(L10n.t(.settingsCursor), isOn: $settings.showsCursor)
                Toggle(L10n.t(.settingsMouseClicks), isOn: $settings.showMouseClicks)
                    .disabled(!settings.showsCursor)
                Toggle(L10n.t(.iosMirrorAlwaysOnTopSetting), isOn: $settings.mirrorAlwaysOnTop)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            app.refreshMicrophones()
        }
    }
}

// MARK: - Permissions

struct PermissionsSettingsView: View {
    @EnvironmentObject private var app: AppCoordinator
    @State private var screenStatus: Permissions.Status = Permissions.screenRecording
    @State private var microphoneStatus: Permissions.Status = Permissions.microphone
    @State private var didRequestScreen = false
    @State private var timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                PermissionCard(
                    icon: "display",
                    title: L10n.t(.permScreenTitle),
                    description: L10n.t(.permScreenDescription),
                    status: screenStatus,
                    primaryTitle: L10n.t(.permRequest),
                    primaryAction: {
                        Permissions.requestScreenRecording()
                        didRequestScreen = true
                        screenStatus = Permissions.screenRecording
                    },
                    settingsAction: Permissions.openScreenRecordingSettings
                )
            }

            Section {
                PermissionCard(
                    icon: "mic",
                    title: L10n.t(.permMicTitle),
                    description: L10n.t(.permMicDescription),
                    status: microphoneStatus,
                    primaryTitle: L10n.t(.permRequest),
                    primaryAction: {
                        Task {
                            _ = await Permissions.requestMicrophone()
                            microphoneStatus = Permissions.microphone
                        }
                    },
                    settingsAction: Permissions.openMicrophoneSettings
                )
            }

            if screenStatus != .granted {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t(.permRestartHint))
                                .font(.system(size: 11))
                                .fixedSize(horizontal: false, vertical: true)
                            if didRequestScreen {
                                Text(L10n.t(.permRestartBanner))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button(L10n.t(.permRelaunch)) {
                            app.relaunch()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            refresh()
        }
        .onReceive(timer) { _ in
            refresh()
        }
    }

    private func refresh() {
        screenStatus = Permissions.screenRecording
        microphoneStatus = Permissions.microphone
    }
}

private struct PermissionCard: View {
    let icon: String
    let title: String
    let description: String
    let status: Permissions.Status
    let primaryTitle: String
    let primaryAction: () -> Void
    let settingsAction: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .frame(width: 26, height: 26)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                    StatusBadge(
                        text: status.localizedName,
                        kind: status == .granted ? .ok : (status == .denied ? .warning : .neutral)
                    )
                }
                Text(description)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if status != .granted {
                        Button(primaryTitle, action: primaryAction)
                            .controlSize(.small)
                    }
                    Button(L10n.t(.permOpenSystemSettings), action: settingsAction)
                        .controlSize(.small)
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Hot key

struct HotKeySettingsView: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle(L10n.t(.settingsHotkeyEnable), isOn: Binding(
                    get: { settings.hotkeyEnabled },
                    set: { newValue in
                        settings.hotkeyEnabled = newValue
                        app.refreshHotKey()
                    }
                ))
                LabeledContent(L10n.t(.settingsHotkey)) {
                    HotKeyRecorderView()
                }
                .disabled(!settings.hotkeyEnabled)
            } footer: {
                Text(L10n.t(.settingsHotkeyHint))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct HotKeyRecorderView: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            isRecording ? stopRecording() : startRecording()
        } label: {
            Text(isRecording
                 ? L10n.t(.settingsHotkeyRecording)
                 : HotKeyModifiers.symbolString(keyCode: settings.hotkeyKeyCode, modifiers: settings.hotkeyModifiers))
                .font(.system(size: 11.5, design: .rounded))
                .frame(minWidth: 108)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 { // escape
                stopRecording()
                return nil
            }
            let carbon = HotKeyModifiers.carbonFlags(from: flags)
            let hasModifier = carbon & (HotKeyModifiers.command | HotKeyModifiers.option | HotKeyModifiers.control) != 0
            guard hasModifier else { return nil }
            settings.hotkeyKeyCode = UInt32(event.keyCode)
            settings.hotkeyModifiers = carbon
            stopRecording()
            app.refreshHotKey()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

// MARK: - About

struct AboutSettingsView: View {
    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 12) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 76, height: 76)
            }
            Text(L10n.t(.appName))
                .font(.system(size: 17, weight: .semibold))
            Text("\(L10n.t(.settingsVersion)) \(version)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(L10n.t(.aboutDescription))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Text(L10n.t(.aboutBuiltWith))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .padding(.top, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

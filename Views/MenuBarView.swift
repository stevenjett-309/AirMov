import AirMovKit
import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var recorder: Recorder
    @EnvironmentObject private var iosMonitor: IOSDeviceMonitor
    @EnvironmentObject private var receiver: AirPlayReceiver

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HairlineDivider()
            permissionBanner
            if recorder.phase.isCapturing {
                recordingSection
            } else {
                startSection
            }
            HairlineDivider()
            iosMirrorSection
            HairlineDivider()
            optionsSection
            HairlineDivider()
            footer
        }
        .frame(width: 302)
        .background(VisualEffectView(material: .popover))
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "record.circle")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.t(.appName))
                    .font(.system(size: 13, weight: .semibold))
                Text(L10n.t(.appTagline))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    @ViewBuilder
    private var permissionBanner: some View {
        if !Permissions.screenRecording.isGranted {
            Button {
                app.openSettings(tab: .permissions)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                    Text(L10n.t(.permNeededBanner))
                        .font(.system(size: 11))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HairlineDivider()
        }
    }

    private var startSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            SectionLabel(text: L10n.t(.sectionRecord))
                .padding(.horizontal, 14)
                .padding(.top, 9)
                .padding(.bottom, 3)

            ActionRow(icon: "display", title: L10n.t(.recordScreen), shortcut: nil) {
                app.recordScreen()
            }
            ActionRow(icon: "macwindow", title: L10n.t(.recordWindow), shortcut: nil) {
                app.openWindowPicker()
            }
            ActionRow(icon: "rectangle.dashed", title: L10n.t(.recordArea), shortcut: nil) {
                app.recordArea()
            }
        }
        .padding(.bottom, 7)
    }

    private var recordingSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                PulsingDot(color: recorder.phase == .paused ? .orange : .red)
                Text(recorder.phase == .paused ? L10n.t(.controlStatePaused) : L10n.t(.controlStateRecording))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(TimeFormat.clock(recorder.elapsed))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button {
                    app.togglePause()
                } label: {
                    Label(
                        recorder.phase == .paused ? L10n.t(.controlResume) : L10n.t(.controlPause),
                        systemImage: recorder.phase == .paused ? "play.fill" : "pause.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)

                Button(role: .destructive) {
                    app.stopRecording()
                } label: {
                    Label(L10n.t(.controlStop), systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .tint(.red)
                .buttonStyle(.borderedProminent)
            }

            if let notice = recorder.notice {
                Text(notice)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var iosMirrorSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            SectionLabel(text: L10n.t(.iosMirrorSection))
                .padding(.horizontal, 14)
                .padding(.top, 9)
                .padding(.bottom, 3)

            if iosMonitor.devices.isEmpty {
                OptionRow(
                    icon: "iphone",
                    title: L10n.t(.iosMirrorNone),
                    trailing: {
                        Text(iosMonitor.isScanning ? L10n.t(.pickerLoading) : "")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                )
                ActionRow(icon: "arrow.clockwise", title: L10n.t(.iosMirrorRescan)) {
                    iosMonitor.refresh()
                }
            } else {
                ForEach(iosMonitor.devices) { device in
                    ActionRow(
                        icon: "iphone",
                        title: device.name,
                        shortcut: device.resolutionDescription
                    ) {
                        app.startMirror(device)
                    }
                }
            }

            ActionRow(icon: "airplayvideo", title: L10n.t(.iosWireless)) {
                app.openWirelessMirror()
            }

            receiverRow

            ActionRow(icon: "questionmark.circle", title: L10n.t(.iosMirrorHelp)) {
                app.showMirrorHelp()
            }
        }
        .padding(.bottom, 7)
    }

    @ViewBuilder
    private var receiverRow: some View {
        switch receiver.state {
        case .notInstalled:
            ActionRow(icon: "airplayvideo", title: L10n.t(.receiverMissing)) {
                app.showReceiverHelp()
            }
        case .stopped, .failed:
            ActionRow(icon: "airplayvideo", title: L10n.t(.receiverStart), shortcut: nil) {
                app.toggleAirPlayReceiver()
            }
        case .starting:
            OptionRow(icon: "airplayvideo", title: L10n.t(.receiverStarting), trailing: {
                ProgressView().controlSize(.mini)
            })
        case .running:
            ActionRow(icon: "airplayvideo", title: L10n.t(.receiverStop), shortcut: nil) {
                app.toggleAirPlayReceiver()
            }
            OptionRow(icon: "info.circle", title: L10n.t(.receiverRunning), trailing: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
            })
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            SectionLabel(text: L10n.t(.sectionOptions))
                .padding(.horizontal, 14)
                .padding(.top, 9)
                .padding(.bottom, 3)

            OptionRow(
                icon: "speaker.wave.2",
                title: L10n.t(.systemAudio),
                trailing: {
                    Toggle("", isOn: $settings.captureSystemAudio)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
            )

            OptionRow(
                icon: "mic",
                title: L10n.t(.microphone),
                trailing: {
                    Toggle("", isOn: $settings.captureMicrophone)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
            )

            OptionRow(icon: "folder", title: L10n.t(.saveTo)) {
                Menu {
                    Button(L10n.t(.folderMovies)) { app.setSaveDirectory(.movies) }
                    Button(L10n.t(.folderDesktop)) { app.setSaveDirectory(.desktop) }
                    Divider()
                    Button(L10n.t(.chooseFolder)) { app.chooseSaveDirectory() }
                } label: {
                    HStack(spacing: 4) {
                        Text(settings.saveDirectoryDisplayName)
                            .font(.system(size: 12))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .padding(.bottom, 7)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button(L10n.t(.moreSettings)) {
                app.openSettings()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)

            Spacer()

            if settings.hotkeyEnabled {
                Text(HotKeyModifiers.symbolString(keyCode: settings.hotkeyKeyCode, modifiers: settings.hotkeyModifiers))
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.tertiary)
            }

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(L10n.t(.quit))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

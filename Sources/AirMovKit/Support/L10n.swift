import Foundation

/// Tiny in-code localization layer.
///
/// The app ships as a hand-assembled bundle, so instead of relying on
/// `.lproj` resources we keep both languages in source. This keeps the
/// packaging step trivial and the strings type checked.
public enum L10n {
    public enum Language: String, Sendable {
        case english = "en"
        case chinese = "zh-Hans"

        static func detect() -> Language {
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.lowercased().hasPrefix("zh") ? .chinese : .english
        }
    }

    public static var current: Language = .detect()

    public enum Key: Sendable {
        // App chrome
        case appName
        case appTagline
        case quit
        case settings
        case about
        case close
        case cancel
        case done
        case choose
        case open
        case revealInFinder
        case delete

        // Menu bar panel
        case sectionRecord
        case recordScreen
        case recordWindow
        case recordArea
        case sectionOptions
        case systemAudio
        case microphone
        case microphoneOff
        case microphoneSystemDefault
        case timer
        case timerNone
        case timerSeconds
        case showCursor
        case showClicks
        case frameRate
        case resolution
        case resolutionNative
        case resolution1080
        case resolution720
        case codec
        case codecHEVC
        case codecH264
        case saveTo
        case chooseFolder
        case folderDesktop
        case folderMovies
        case recordingInProgress
        case stopRecording
        case pauseRecording
        case resumeRecording
        case moreSettings

        // iPhone mirroring
        case iosMirrorSection
        case iosMirrorNone
        case iosMirrorRescan
        case iosMirrorHelp
        case iosMirrorConnecting
        case iosMirrorHint
        case iosMirrorDisconnected
        case iosMirrorReconnectHint
        case iosMirrorFailed
        case iosMirrorAlwaysOnTop
        case iosMirrorActualSize
        case iosMirrorFullscreen
        case iosMirrorCameraDenied
        case iosMirrorHelpTitle
        case iosMirrorHelpText
        case iosMirrorAlwaysOnTopSetting
        case iosWireless
        case iosWirelessHint
        case iosWirelessEnded
        case iosWirelessWaiting
        case noticeMicFallback
        case receiverSection
        case receiverStart
        case receiverStop
        case receiverStarting
        case receiverRunning
        case receiverMissing
        case receiverHelp
        case receiverHelpTitle
        case receiverHelpText

        // Control bar
        case controlStop
        case controlPause
        case controlResume
        case controlStateRecording
        case controlStatePaused

        // Countdown
        case countdownTitle

        // Window picker
        case pickerTitle
        case pickerSubtitle
        case pickerSearch
        case pickerEmpty
        case pickerLoading
        case pickerWindowCount
        case pickerRecordButton
        case pickerOwnApp

        // Area selector
        case areaTitle
        case areaHint
        case areaCancelHint
        case areaTooSmall

        // Settings
        case settingsWindowTitle
        case settingsGeneral
        case settingsCapture
        case settingsAudio
        case settingsPermissions
        case settingsHotkey
        case settingsSaveLocation
        case settingsShowThumbnail
        case settingsRevealAfterStop
        case settingsLaunchAtLogin
        case settingsCountdown
        case settingsSystemAudio
        case settingsMicrophone
        case settingsMicDevice
        case settingsCursor
        case settingsMouseClicks
        case settingsFrameRate
        case settingsResolution
        case settingsCodec
        case settingsCodecHint
        case settingsQualityHint
        case settingsHotkeyEnable
        case settingsHotkeyHint
        case settingsHotkeyRecorder
        case settingsHotkeyRecording
        case settingsLanguage
        case settingsLanguageSystem
        case settingsLanguageChinese
        case settingsLanguageEnglish
        case settingsVersion

        // Permissions
        case permScreenTitle
        case permScreenDescription
        case permMicTitle
        case permMicDescription
        case permGranted
        case permDenied
        case permNotDetermined
        case permOpenSystemSettings
        case permRequest
        case permRestartHint
        case permRelaunch
        case permNeededBanner
        case permRestartBanner

        // Errors / notices
        case errorScreenPermission
        case errorMicPermission
        case errorNoContent
        case errorTargetUnavailable
        case errorWriter
        case errorStream
        case errorNoFrames
        case errorDiskSpace
        case errorCancelled
        case errorUnknown
        case errorFileInUse
        case warnMicDisabled
        case warnDRMAudio
        case warnLowDiskSpace
        case resultSaved
        case resultOpenInPlayer

        // About
        case aboutDescription
        case aboutBuiltWith
    }

    public static func t(_ key: Key) -> String {
        let pair = strings(key)
        return current == .chinese ? pair.zh : pair.en
    }

    public static func t(_ key: Key, _ argument: String) -> String {
        String(format: t(key), argument)
    }

    private static func strings(_ key: Key) -> (zh: String, en: String) {
        switch key {
        case .appName: return ("AirMov", "AirMov")
        case .appTagline: return ("内录系统声音的屏幕录制", "Screen recording with internal audio")
        case .quit: return ("退出 AirMov", "Quit AirMov")
        case .settings: return ("设置…", "Settings…")
        case .about: return ("关于 AirMov", "About AirMov")
        case .close: return ("关闭", "Close")
        case .cancel: return ("取消", "Cancel")
        case .done: return ("完成", "Done")
        case .choose: return ("选择…", "Choose…")
        case .open: return ("打开", "Open")
        case .revealInFinder: return ("在访达中显示", "Show in Finder")
        case .delete: return ("删除", "Delete")

        case .sectionRecord: return ("开始录制", "Start recording")
        case .recordScreen: return ("录制整个屏幕", "Record entire screen")
        case .recordWindow: return ("录制窗口", "Record a window")
        case .recordArea: return ("录制所选区域", "Record selected portion")
        case .sectionOptions: return ("选项", "Options")
        case .systemAudio: return ("录制系统声音", "Capture system audio")
        case .microphone: return ("录制麦克风", "Capture microphone")
        case .microphoneOff: return ("不录制", "None")
        case .microphoneSystemDefault: return ("系统默认麦克风", "System default microphone")
        case .timer: return ("倒计时", "Timer")
        case .timerNone: return ("无", "None")
        case .timerSeconds: return ("%d 秒", "%d seconds")
        case .showCursor: return ("显示鼠标指针", "Show mouse pointer")
        case .showClicks: return ("显示鼠标点按", "Show mouse clicks")
        case .frameRate: return ("帧率", "Frame rate")
        case .resolution: return ("分辨率", "Resolution")
        case .resolutionNative: return ("原始分辨率", "Native")
        case .resolution1080: return ("1080p", "1080p")
        case .resolution720: return ("720p", "720p")
        case .codec: return ("编码格式", "Video codec")
        case .codecHEVC: return ("HEVC（更小）", "HEVC (smaller)")
        case .codecH264: return ("H.264（更通用）", "H.264 (compatible)")
        case .saveTo: return ("存储到", "Save to")
        case .chooseFolder: return ("选择文件夹…", "Choose folder…")
        case .folderDesktop: return ("桌面", "Desktop")
        case .folderMovies: return ("影片", "Movies")
        case .recordingInProgress: return ("正在录制", "Recording")
        case .stopRecording: return ("停止录制", "Stop recording")
        case .pauseRecording: return ("暂停", "Pause")
        case .resumeRecording: return ("继续", "Resume")
        case .moreSettings: return ("更多设置…", "More settings…")

        case .iosMirrorSection: return ("iPhone 投屏", "iPhone mirroring")
        case .iosMirrorNone: return ("未检测到 iPhone", "No iPhone detected")
        case .iosMirrorRescan: return ("重新扫描", "Rescan")
        case .iosMirrorHelp: return ("如何连接…", "How to connect…")
        case .iosMirrorConnecting: return ("正在连接 iPhone…", "Connecting to iPhone…")
        case .iosMirrorHint: return ("请保持数据线连接并解锁 iPhone", "Keep the cable connected and unlock the iPhone")
        case .iosMirrorDisconnected: return ("iPhone 已断开连接", "iPhone disconnected")
        case .iosMirrorReconnectHint: return ("重新插好数据线后，可从菜单栏再次投屏", "Reconnect the cable, then start mirroring again from the menu bar")
        case .iosMirrorFailed: return ("无法开始投屏", "Unable to start mirroring")
        case .iosMirrorAlwaysOnTop: return ("窗口置顶", "Keep on top")
        case .iosMirrorActualSize: return ("原始大小", "Actual size")
        case .iosMirrorFullscreen: return ("全屏", "Full screen")
        case .iosMirrorCameraDenied: return ("需要「相机」权限：系统把 iPhone 屏幕采集归在相机权限下。请在系统设置 → 隐私与安全性 → 相机中允许 AirMov。", "Camera access is required: macOS treats iPhone screen capture as a camera. Allow AirMov in System Settings → Privacy & Security → Camera.")
        case .iosMirrorHelpTitle: return ("用数据线连接 iPhone", "Connect the iPhone with a cable")
        case .iosMirrorHelpText: return ("1. 用数据线把 iPhone 连到 Mac。\n2. 解锁 iPhone，在手机上点「信任」并输入密码。\n3. 首次投屏时，macOS 会请求「相机」权限——iPhone 屏幕采集在系统里属于相机权限。\n4. 回到菜单栏 → iPhone 投屏 → 点设备名称。\n\n画质说明：USB 投屏是原生分辨率、原生帧率（与 QuickTime 录屏相同），延迟最低。无线（AirPlay 或 iPhone 镜像）由 Apple 编码压缩，且 iPhone 镜像窗口被系统保护、第三方无法抓取，不适合直播软件采集。", "1. Connect the iPhone to the Mac with a cable.\n2. Unlock the iPhone, tap Trust and enter the passcode.\n3. The first time, macOS asks for Camera access — iPhone screen capture is a camera-class device.\n4. Menu bar → iPhone mirroring → pick the device.\n\nQuality: USB gives the native resolution and frame rate (same path as QuickTime) with the lowest latency. Wireless (AirPlay or iPhone Mirroring) is re-encoded by Apple, and the iPhone Mirroring window is protected from capture, so streaming software cannot use it.")
        case .iosMirrorAlwaysOnTopSetting: return ("iPhone 投屏窗口默认置顶", "Keep iPhone mirror windows on top")
        case .iosWireless: return ("无线投屏窗口", "Wireless mirror window")
        case .iosWirelessHint: return ("先在「iPhone 镜像」里连接手机，或从 iPhone 控制中心「屏幕镜像」投到这台 Mac。投屏窗口出现后，再点这里；本窗口可被直播软件用「窗口采集」识别。", "Connect the phone in iPhone Mirroring first, or AirPlay to this Mac from Control Center. Then click here; streaming software can capture this window by window.")
        case .iosWirelessEnded: return ("投屏已结束", "Mirror ended")
        case .iosWirelessWaiting: return ("等待投屏画面…", "Waiting for the mirror…")
        case .noticeMicFallback: return ("麦克风启动失败，已自动改为只录系统声音", "The microphone could not start; recording system audio only")
        case .receiverSection: return ("AirPlay 接收器", "AirPlay receiver")
        case .receiverStart: return ("启动接收器", "Start receiver")
        case .receiverStop: return ("停止接收器", "Stop receiver")
        case .receiverStarting: return ("正在启动…", "Starting…")
        case .receiverRunning: return ("手机控制中心 → 屏幕镜像 → AirMov", "Control Center → Screen Mirroring → AirMov")
        case .receiverMissing: return ("未安装（需要 UxPlay）", "Not installed (UxPlay required)")
        case .receiverHelp: return ("使用说明…", "How to use…")
        case .receiverHelpTitle: return ("用 AirPlay 接收器投屏", "Mirror through the AirPlay receiver")
        case .receiverHelpText: return ("1. 菜单栏 → AirPlay 接收器 → 启动接收器。\n2. iPhone 控制中心 → 屏幕镜像 → 选「AirMov」。\n3. 屏幕上出现「OpenGL renderer」窗口，里面就是手机画面；手机会照常可以玩，电脑也照常可以操作。\n4. 直播软件里加「窗口采集」，选这个窗口即可。\n\n提示：如果「屏幕镜像」列表里同时有这台 Mac 的名字（系统自带接收器），请选 AirMov 那个；系统接收器会全屏接管电脑。", "1. Menu bar → AirPlay receiver → Start receiver.\n2. iPhone Control Center → Screen Mirroring → choose AirMov.\n3. An \"OpenGL renderer\" window shows the phone screen; the phone stays playable and the Mac stays usable.\n4. Add a Window Capture in your streaming app and pick that window.\n\nTip: if the Screen Mirroring list also shows this Mac's own name (the system receiver), choose the AirMov one — the system receiver takes over the whole screen.")

        case .controlStop: return ("停止", "Stop")
        case .controlPause: return ("暂停", "Pause")
        case .controlResume: return ("继续", "Resume")
        case .controlStateRecording: return ("正在录制", "Recording")
        case .controlStatePaused: return ("已暂停", "Paused")

        case .countdownTitle: return ("即将开始录制", "Starting soon")

        case .pickerTitle: return ("选择要录制的窗口", "Choose a window to record")
        case .pickerSubtitle: return ("只会录制这个窗口，以及它发出的声音。", "Only this window and its audio will be recorded.")
        case .pickerSearch: return ("搜索窗口", "Search windows")
        case .pickerEmpty: return ("没有找到可录制的窗口", "No recordable windows found")
        case .pickerLoading: return ("正在读取窗口…", "Loading windows…")
        case .pickerWindowCount: return ("%d 个窗口", "%d windows")
        case .pickerRecordButton: return ("开始录制", "Start recording")
        case .pickerOwnApp: return ("AirMov", "AirMov")

        case .areaTitle: return ("选择录制区域", "Select a recording area")
        case .areaHint: return ("拖动鼠标选择区域", "Drag to select an area")
        case .areaCancelHint: return ("按 Esc 取消", "Press Esc to cancel")
        case .areaTooSmall: return ("所选区域太小", "Selection is too small")

        case .settingsWindowTitle: return ("AirMov 设置", "AirMov Settings")
        case .settingsGeneral: return ("通用", "General")
        case .settingsCapture: return ("录制", "Capture")
        case .settingsAudio: return ("声音", "Audio")
        case .settingsPermissions: return ("权限", "Permissions")
        case .settingsHotkey: return ("快捷键", "Shortcut")
        case .settingsSaveLocation: return ("存储位置", "Save location")
        case .settingsShowThumbnail: return ("录制结束后显示预览", "Show a preview when recording ends")
        case .settingsRevealAfterStop: return ("在访达中显示录好的文件", "Reveal the recording in Finder")
        case .settingsLaunchAtLogin: return ("登录时自动启动", "Launch at login")
        case .settingsCountdown: return ("开始前倒计时", "Countdown before recording")
        case .settingsSystemAudio: return ("系统声音", "System audio")
        case .settingsMicrophone: return ("麦克风", "Microphone")
        case .settingsMicDevice: return ("麦克风设备", "Microphone device")
        case .settingsCursor: return ("鼠标指针", "Mouse pointer")
        case .settingsMouseClicks: return ("鼠标点按高亮", "Highlight mouse clicks")
        case .settingsFrameRate: return ("帧率", "Frame rate")
        case .settingsResolution: return ("分辨率", "Resolution")
        case .settingsCodec: return ("编码格式", "Video codec")
        case .settingsCodecHint: return ("HEVC 体积更小；H.264 兼容性更好。", "HEVC produces smaller files; H.264 is more compatible.")
        case .settingsQualityHint: return ("更高的帧率与分辨率会让文件更大。", "Higher frame rates and resolutions produce larger files.")
        case .settingsHotkeyEnable: return ("启用快捷键", "Enable shortcut")
        case .settingsHotkeyHint: return ("在任何地方按下即可开始或停止录制。", "Start or stop recording from anywhere.")
        case .settingsHotkeyRecorder: return ("点击后按下新的组合键", "Click, then press a new key combination")
        case .settingsHotkeyRecording: return ("请按下组合键…", "Press a key combination…")
        case .settingsLanguage: return ("语言", "Language")
        case .settingsLanguageSystem: return ("跟随系统", "System")
        case .settingsLanguageChinese: return ("简体中文", "简体中文")
        case .settingsLanguageEnglish: return ("English", "English")
        case .settingsVersion: return ("版本", "Version")

        case .permScreenTitle: return ("屏幕与系统音频录制", "Screen & System Audio Recording")
        case .permScreenDescription: return ("macOS 需要你允许 AirMov 读取屏幕画面和系统声音。授权后请重新启动 AirMov。", "macOS requires permission for AirMov to read your screen and system audio. Restart AirMov after granting access.")
        case .permMicTitle: return ("麦克风", "Microphone")
        case .permMicDescription: return ("用于在录制中混入你的声音。", "Used to mix your voice into the recording.")
        case .permGranted: return ("已授权", "Granted")
        case .permDenied: return ("已拒绝", "Denied")
        case .permNotDetermined: return ("未授权", "Not granted")
        case .permOpenSystemSettings: return ("打开系统设置", "Open System Settings")
        case .permRequest: return ("请求授权", "Request access")
        case .permRestartHint: return ("首次授权后，需要重新启动 AirMov 才能生效。", "After granting access for the first time, restart AirMov to apply it.")
        case .permRelaunch: return ("重新启动 AirMov", "Relaunch AirMov")
        case .permNeededBanner: return ("还没有屏幕录制权限，点击授权", "Screen Recording permission is required — grant access")
        case .permRestartBanner: return ("已授权，重新启动 AirMov 后生效", "Permission granted — relaunch AirMov to apply")

        case .errorScreenPermission: return ("还没有「屏幕录制」权限。请在系统设置 → 隐私与安全性 → 屏幕与系统音频录制中允许 AirMov，然后重新启动本应用。", "AirMov does not have Screen Recording permission. Allow it in System Settings → Privacy & Security → Screen & System Audio Recording, then relaunch AirMov.")
        case .errorMicPermission: return ("麦克风权限被拒绝，已改为只录制系统声音。", "Microphone access was denied. Only system audio will be recorded.")
        case .errorNoContent: return ("无法读取可录制的内容。请检查屏幕录制权限。", "Could not read the recordable content. Check Screen Recording permission.")
        case .errorTargetUnavailable: return ("要录制的屏幕或窗口已经不可用。", "The display or window you wanted to record is no longer available.")
        case .errorWriter: return ("无法写入录制文件：%@", "Could not write the recording: %@")
        case .errorStream: return ("屏幕捕捉中断：%@", "Screen capture stopped: %@")
        case .errorNoFrames: return ("没有捕捉到任何画面。请确认录制目标仍在屏幕上。", "No frames were captured. Make sure the target is still on screen.")
        case .errorDiskSpace: return ("磁盘剩余空间不足，至少需要 2 GB。", "Not enough free disk space. At least 2 GB is required.")
        case .errorCancelled: return ("已取消录制。", "Recording cancelled.")
        case .errorUnknown: return ("发生了未知错误。", "An unknown error occurred.")
        case .errorFileInUse: return ("无法写入该文件，请换一个存储位置。", "The file could not be written. Choose another save location.")
        case .warnMicDisabled: return ("麦克风不可用，本次只录制系统声音。", "The microphone is unavailable. Only system audio was recorded.")
        case .warnDRMAudio: return ("提示：受版权保护的 App（如 Apple Music、TV、Safari 中的流媒体）系统声音可能为静音，这是 macOS 的限制。", "Note: DRM-protected apps (such as Apple Music, TV, or streaming services in Safari) may record silent audio. This is a macOS limitation.")
        case .warnLowDiskSpace: return ("磁盘空间不足 5 GB，长时间录制可能失败。", "Less than 5 GB free. Long recordings may fail.")
        case .resultSaved: return ("录制已保存", "Recording saved")
        case .resultOpenInPlayer: return ("播放", "Play")

        case .aboutDescription: return ("一个原生、轻量的 macOS 屏幕录制工具，能够直接录制电脑内部播放的声音。", "A native, lightweight screen recorder for macOS that can capture the audio your Mac is playing.")
        case .aboutBuiltWith: return ("使用 ScreenCaptureKit 与 AVFoundation 构建", "Built with ScreenCaptureKit and AVFoundation")
        }
    }
}

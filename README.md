# AirMov

一个原生、轻量的 macOS 屏幕录制工具。它和系统自带录屏最大的区别只有一个，但很关键：**可以直接录到电脑内部播放的声音**（系统声音），而不需要安装虚拟声卡驱动。

**[1.2.2 更新记录](#更新记录)** · 修复空帧导致的录制文件写入失败，并改善开启麦克风时的录制稳定性。

![AirMov 菜单栏](docs/screenshots/menu-popover.png)

## 功能

- **录制系统声音**：基于 ScreenCaptureKit 的音频捕获，48 kHz 立体声，直接混入视频文件，无需 BlackHole / Loopback 之类的虚拟驱动。
- **麦克风混音**：系统声音 + 麦克风实时混音到同一条 AAC 音轨，不需要事后对齐。
- **和原生一致的录制范围**：整个屏幕、单个窗口（含该 App 的声音）、拖动选择的区域。
- **暂停 / 继续**：暂停期间音视频时间线同步压缩，不会留下空白。
- **菜单栏常驻**：不占 Dock，菜单栏显示录制时长；录制时有悬浮控制条（不进入画面）。
- **录制结束预览**：右下角浮出缩略图，可直接播放 / 在访达中显示。
- **细节**：鼠标指针、鼠标点按高亮、倒计时、HEVC / H.264、30 / 60 fps、原生 Retina 分辨率或 1080p / 720p、全局快捷键（默认 ⌃⌥⌘R）、中英文界面。

| 录制中的控制条 | 录制结束预览 |
| --- | --- |
| ![控制条](docs/screenshots/control-bar.png) | ![预览](docs/screenshots/thumbnail.png) |

| 设置 | 权限 |
| --- | --- |
| ![设置](docs/screenshots/settings-general.png) | ![权限](docs/screenshots/settings-permissions.png) |

## 系统要求

- macOS 15.0 或更新（在 macOS 26 / 27 上开发和测试）。

## 构建与安装

```bash
make build          # 生成 build/AirMov.app
make run            # 构建并打开
make install        # 复制到 /Applications
make test           # 运行单元测试
```

也可以直接调用 `./scripts/build.sh release`。构建产物是一个完整、可双击运行的 `.app`。

> 默认使用 ad-hoc 签名。**每次重新构建后，系统都会要求重新授予「屏幕录制」权限**（签名哈希变了）。
> 如果你有 Apple Development 证书，可以这样签出稳定权限：
>
> ```bash
> AIRMOV_SIGN_IDENTITY="Apple Development: 你的名字 (TEAMID)" ./scripts/build.sh
> ```

## 首次使用

1. 打开 AirMov（菜单栏会出现一个录制图标）。
2. 首次启动会直接打开「设置 → 权限」。
3. 点击「请求授权」，在系统弹窗中允许，然后**重启 AirMov**。
   - 系统设置路径：隐私与安全性 → 屏幕与系统音频录制 → 允许 AirMov。
4. 需要使用麦克风时，在同一页面授予麦克风权限。

## 使用

- 点击菜单栏图标：
  - **录制整个屏幕**：录制鼠标所在的那块屏幕。
  - **录制窗口**：在列表里选一个窗口，只录这个窗口和它发出的声音。
  - **录制所选区域**：拖动框选，Esc 取消。
- 录制中：菜单栏显示 `● 00:12`，屏幕顶部有悬浮控制条，可暂停 / 停止。
- 停止后：文件保存到「影片」（可在菜单栏或设置里修改），并弹出预览缩略图。
- 全局快捷键 **⌃⌥⌘R**：开始 / 停止录制（可在设置里修改）。

## 为什么能录到系统声音

macOS 自带的 ⌘⇧5 录屏不记录系统声音。AirMov 使用 Apple 的 **ScreenCaptureKit**：

1. `SCStream` 同时打开 `.screen`、`.audio`（系统声音）和 `.microphone`（麦克风）三个输出；
2. 系统声音是 48 kHz 立体声 Float32，麦克风是设备原生格式；
3. 两个音频流按**首个视频帧的时间戳**对齐到同一条 48 kHz 时间线，由 `AVAudioConverter` 统一格式后在采样级相加；
4. 混音结果交给 `AVAssetWriter` 编成 AAC（192 kbps），与 H.264 / HEVC 视频封装进同一个 MP4。

音频输出刻意“不超前于视频”：混音器只产出到当前时刻为止的音频，落后超过 300 ms 时才补静音，所以不会因为缓冲抖动产生累积偏移。

## iPhone 投屏

菜单栏 → **iPhone 投屏** → 选择设备。

- **连接方式**：数据线（USB）。这是 Apple 给第三方 App 的唯一原生通道，和 QuickTime 的「影片录制」用的是同一套 CoreMediaIO 采集，分辨率/帧率都是手机原生（例如 2796×1290 @ 60fps），延迟最低。
- **首次使用**：会请求「相机」权限——macOS 把 iOS 屏幕采集归类为相机设备，这是系统行为。
- **窗口操作**：置顶、原始大小（1:1 像素）、全屏。窗口本身也能被「录制窗口」当成录制目标。
### AirPlay 接收器（UxPlay）

菜单栏 → **AirPlay 接收器 → 启动接收器**（首次约 2–3 秒扫描插件）。

1. iPhone 控制中心 → **屏幕镜像** → 选 **AirMov**；
2. 屏幕上出现 **「OpenGL renderer」** 窗口，里面就是手机画面——手机照常玩、电脑照常操作；
3. 直播软件用 **窗口采集** 选中该窗口即可（实测可采，非黑）。

说明：

- 接收器是开源项目 **UxPlay**（GPLv3），由 `scripts/install-uxplay.sh` 编译并被打包进 App；
  它包含逆向实现的 FairPlay 解密，仅供个人使用，iOS 大版本升级后可能需要重新编译。
- 系统自带的「隔空播放接收器」会占用 7000 端口，并且是全屏接管；建议在
  系统设置 → 通用 → 隔空投送与接力 里**关闭**它，屏幕镜像列表里就只会剩 AirMov。
- 接收器作为 AirMov 的子进程运行，退出 AirMov 即停止；日志在 `~/Library/Logs/AirMov/receiver.log`。

### 无线投屏窗口

菜单栏 → **iPhone 投屏 → 无线投屏窗口**。

1. 先在「iPhone 镜像」里连上手机（或从 iPhone 控制中心 AirPlay 到这台 Mac）；
2. 点「无线投屏窗口」，出现一个无边框的手机比例窗口；
3. 直播软件用 **窗口采集** 选中它即可（窗口标题就是「iPhone镜像」）。

原理：系统镜像窗口本身被 macOS 禁止「窗口采集」（抓到是黑的），但它的像素在显示器合成结果里是可见的，
所以 AirMov 用**显示器采集**取画面、在图层里裁剪成手机区域，再画进自己的普通窗口——这个窗口没有保护，任何软件都能窗口采集。
把源窗口拖大，采集窗口会跟着变大（像素也更多）。

- **关于无线**：macOS 没有给第三方 App 的无线「原画」通道。
  - AirPlay 到 Mac 由 Apple 编码压缩，分辨率/帧率不可控，且由系统全屏呈现；
  - iPhone 镜像（macOS 15+）的窗口**受系统保护，第三方抓取是纯黑**（实测：同样条件下系统设置窗口平均亮度 65.7，iPhone 镜像窗口为 0），所以直播软件也抓不到它。
  - 如果需要无线并且能接受压缩画质，可以用 AirPlay + 直播软件的「屏幕采集」；需要 1080p60 以上稳定画质和最低延迟，请用 USB。

## 已知限制

- **受版权保护的内容**（Apple Music 的受保护曲目、TV App、Safari 中的 Netflix 等）系统声音会被系统静音，这是 macOS 的限制，任何基于 ScreenCaptureKit 的 App 都一样。
- 窗口录制时，声音只包含该窗口所属 App 的声音。
- 录制「整个屏幕」时，AirMov 自己的窗口会被排除在画面外。
- 只支持 macOS 15+（麦克风混录依赖 `SCStreamConfiguration.captureMicrophone`）。
- 悬浮控制条使用 `sharingType = .none`，不会被录进去。

## 诊断

```bash
# 查看权限、显示器、麦克风状态
./build/AirMov.app/Contents/MacOS/AirMov --diagnose

# 端到端自检：录制屏幕右上角 64x64 区域 + 系统声音，验证音轨非静音后删除文件
./build/AirMov.app/Contents/MacOS/AirMov --capture-test 3
```

`--capture-test` 会播放一小段 1 kHz 测试音，用它来确认系统声音链路是否正常。

加上 `--mic` 可同时测试麦克风采集。独立的 `--audio-test` 使用模拟音频，不需要录屏权限。1.2.2 的 Release 构建中，这项自检可能在编码器尚未就绪时写入数据，误报 `append failed: unknown`。遇到这种情况，请用 `make test` 检查 MP4 写入和音轨内容。

## 项目结构

```
Sources/
  AirMovKit/                 可测试的核心库
    Capture/
      Recorder.swift         录制状态机（权限、倒计时、暂停、停止）
      CapturePipeline.swift  SCStream + AVAssetWriter，全部在一条串行队列上
      MediaWriter.swift      MP4 / H.264 / HEVC / AAC 封装
      AudioMixer.swift       双路音频时间线对齐与混音
      AudioFIFO.swift        无锁环形缓冲
      AudioSampleBufferFactory.swift  PCM → CMSampleBuffer
    Store/AppSettings.swift  UserDefaults 持久化
    System/                  权限、全局快捷键、本地化
  AirMov/                    菜单栏 App（AppKit + SwiftUI）
Tests/AirMovKitTests/        音频缓冲、混音、MP4 封装测试
scripts/build.sh             构建 .app
scripts/make-icon.py         生成图标
```

## 开发

```bash
swift build                 # 编译
swift test                  # 测试（含真实 MP4 写入与音轨内容校验）
swift run AirMov -- --diagnose  # 以命令行方式运行
```

调试构建里还有几个仅用于检查界面的开关（`./scripts/build.sh debug` 后可用）：

```bash
./build/AirMov.app/Contents/MacOS/AirMov --demo-ui panels      # 显示悬浮控制条和缩略图
./build/AirMov.app/Contents/MacOS/AirMov --demo-ui record      # 真实录制 AirMov 窗口 3.5 秒
./build/AirMov.app/Contents/MacOS/AirMov --snapshot build/snapshots
```

## 更新记录

### 1.2.2（构建号 9）

- **修复「没有捕捉到任何画面」和「无法写入录制文件」**。macOS 有时只在第一帧返回录制状态，没有实际画面。AirMov 现在从第一帧有效画面开始计时，跳过空视频帧和空音频数据，避免一次无效写入导致整段录制失败（错误码 `-16122`）。
- **补充写入失败日志**。写入失败时，日志会记录样本数和数据就绪状态。视频日志还会标明是否有画面，音频日志会列出字节数。

### 1.2.1

- **修复开启麦克风后录制无法启动或刚开始就中断的问题**。如果所选麦克风已断开，AirMov 会改用系统默认麦克风。如果开启麦克风后启动失败，或录制开始不到 2 秒就意外停止，AirMov 会关闭麦克风并自动重试一次。重试时不采集麦克风声音，系统声音仍按原设置录制。
- **过滤异常音频数据**。混音时将无效数值（NaN 和无穷大）替换为静音，避免影响 AAC 编码。

### 1.2.0 及更早版本

- **1.2.0** —— 内置 **AirPlay 接收器（UxPlay）**：菜单栏一键启动/停止，手机「屏幕镜像」选 AirMov 即可，
  投屏渲染在普通窗口里（实测可被窗口采集），手机照常玩、电脑照常操作。接收器随 App 打包（GPLv3，见下）。
- **1.1.2** —— 无线投屏窗口支持 **AirPlay 屏幕镜像**（AirPlay 不创建窗口，改为抓显示器画面 + 从像素里自动识别手机矩形）；
  实测你那张镜像截图的识别结果为 732×1596、比例 0.459。
- **1.1.1** —— 新增 **无线投屏窗口**：把系统「iPhone 镜像」的画面转成 AirMov 自己的普通窗口，
  直播软件可以用「窗口采集」直接识别（窗口采集实测平均亮度 73.7，非黑）。
- **1.1.0** —— 新增 **iPhone 投屏**（USB，原生分辨率 + 原生帧率，与 QuickTime 同一条 CoreMediaIO 屏幕采集通道）：
  菜单栏「iPhone 投屏」→ 选择设备 → 出现可置顶、可 1:1、可全屏的投屏窗口；该窗口也能被「录制窗口」选中录制。
- **1.0.2** —— 权限流程加固：菜单栏直接提示缺少授权；权限页常驻「重新启动 AirMov」；
  在系统设置里授权后 App 会自动发现并提示重启；新增 `--diagnose-out` 便于排查权限状态；
  `make reinstall` 会重装并清除旧的授权记录。
- **1.0.1** —— 修复录制后声音断续 / 大片静音：音频链路独立队列、按数据驱动出帧、编码器背压时不再丢样本；新增 `audio coverage` 自检指标。
- **1.0.0** —— 首个版本。

## 常见问题

**双击后提示“无法打开，因为无法验证开发者”**
本地构建的包没有隔离属性，一般不会出现。如果出现：右键点 App → 打开 → 仍要打开。

**授权后仍然提示没有屏幕录制权限（或系统设置里开关明明开着）**

这是 ad-hoc 签名 + 重新编译导致的老问题：二进制一改，系统就把它当成一个新 App，
之前那条授权记录（绑定旧二进制的哈希）不再匹配，但系统设置里的开关仍然显示「开着」。
表现就是：你明明授权了，App 还是说没权限。

处理办法：

```bash
make reset-permission     # 等价于 tccutil reset ScreenCapture com.airmov.AirMov
open /Applications/AirMov.app
```

然后在「设置 → 权限」里点 **请求授权** → 系统弹窗里允许 → 用页面底部的 **重新启动 AirMov** 重启一次。

**想彻底避免反复授权**：用固定身份签名，让系统认得「还是同一个 App」。

1. 打开「钥匙串访问 → 证书助理 → 创建证书」，名称填 `AirMov Local`，证书类型选「代码签名」，然后创建并信任；
2. 构建时指定身份：

```bash
AIRMOV_SIGN_IDENTITY="AirMov Local" ./scripts/build.sh
```

之后每次重新编译都会用同一个证书，屏幕录制授权不会失效。

**录出来的文件没有声音**
1. 确认菜单栏里「录制系统声音」是打开的；
2. 如果录制的是单个窗口，声音只包含该 App 的声音；
3. 受版权保护的播放内容（Apple Music、TV、Safari 中的流媒体）系统会静音，这是 macOS 的限制；
4. 终端自检：`AirMov --capture-test 5`，看 `audio peak` 是否大于 0.01、`audio coverage` 是否在 85% 以上。

**声音断断续续 / 一大段静音**

1.0.1 已修复：早期版本里音频混音器和 4K 视频编码挤在同一条串行队列上，
队列被占满时混音器会"按时间补静音"，随后到达的真实音频被当成过期数据丢弃，
于是录出来是一段一段的声音。

现在的设计：

- 音频有独立的串行队列（ScreenCaptureKit 的 `.audio` / `.microphone` 回调直接投递到这条队列），4K 视频编码再重也不会挡住它；
- 混音泵只输出"缓冲区里确实已有的数据"，**永远不会越过数据末端去补静音**，所以迟到的音频也只是晚一点写进文件，不会被丢掉；
- 某个音源超过 2 秒没有新数据（例如拔掉麦克风）时才会被跳过，由时间线补静音，不会拖住另一路；
- 写文件来不及（编码器背压）时先等输入就绪，不再"边丢边推进"。

自检命令会打印 `audio coverage`（音频覆盖了多大比例的时间轴），修复后 4K 满负载下实测 93%–95%。

**控制条在哪？**
录制开始后出现在屏幕顶部中间（菜单栏下方），可以拖动。它不会被录进视频。

**文件存在哪？**
默认「影片」文件夹，文件名形如 `屏幕录制 2026-11-23 18.43.42.mp4`。可在菜单栏或设置里修改。

## 卸载

把 `/Applications/AirMov.app` 拖到废纸篓，然后在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」里移除 AirMov。

## 许可

仅供个人使用可分享


<img src="Resources/Brand/icon-1024.png" alt="Talkin" width="96">

# Talkin

**[访问 Talkin 官网](https://jilin1005.github.io/Talkin/)** · [预览五种字幕主题](https://jilin1005.github.io/Talkin/#captions) · [安装指南](https://jilin1005.github.io/Talkin/#install)

**[下载 Talkin v0.1.6 · macOS DMG](https://github.com/jilin1005/Talkin/releases/download/v0.1.6/Talkin-0.1.6-arm64.dmg)** · [所有版本](https://github.com/jilin1005/Talkin/releases) · Apple 芯片，macOS 26 及以上

macOS 菜单栏双向同传工具。对方说外语，你看双语字幕；你说中文，Talkin 把译文读进虚拟麦克风。也可以只看字幕，自己开口回答。

## 让 Agent 帮你安装

复制下面整段，发给能操作你这台 Mac 的 Agent：

```text
请帮我在这台 Mac 上安装或更新 Talkin，使用官方仓库 https://github.com/jilin1005/Talkin 的最新稳定版。
1. 先检查是否为 Apple 芯片、macOS 26 或更新版本，并检查 /Applications 和 ~/Applications 中是否已有 Talkin。版本相同或更高则不重复安装；有多份时先问我保留哪份。
2. 从 https://github.com/jilin1005/Talkin/releases/latest 下载同一版本的 Talkin-*-arm64.dmg 和对应 .dmg.sha256，不要下载 Source code。比对 SHA-256，校验缺失或不一致就停止。只读挂载 DMG，检查 Talkin.app 的签名完整性、版本及 Bundle ID（com.jilin1005.Talkin）。本地临时签名不代表已通过 Apple 公证。
3. 更新时若应用正在同传，先问我再结束。正常退出应用，备份原应用后在原路径更新，保留设置与会话记录。首次安装到 /Applications；若不可写，先询问是否改用 ~/Applications。不要自行提权或安装额外驱动。
4. 弹出磁盘映像，核对已安装的版本和路径，用访达方式打开应用并确认是否启动。报告结果和下一步。遇到系统拦截或授权提示请停下让我操作，不要移除隔离属性、关闭 Gatekeeper、重置或代授隐私权限，也不要自行开始录音。
```

基于 [zhitongblog / Hushpiece（耳语同传）](https://github.com/zhitongblog/hushpiece/tree/v1.1.0) 二次开发。感谢原作者 xiangdong li 提供的本地同传、音频路由和字幕实现。Talkin 独立维护，沿用 [MIT 许可证](LICENSE)，不是原作官方版本。

## 安装

1. 下载 [Talkin-0.1.6-arm64.dmg](https://github.com/jilin1005/Talkin/releases/download/v0.1.6/Talkin-0.1.6-arm64.dmg)，无需编译或安装开发工具。
2. 双击打开磁盘映像，把 `Talkin.app` 拖到 `Applications`（应用程序）。升级前先退出旧版本。
3. 在「应用程序」里打开 Talkin，点击菜单栏的「T × 文」图标。首次下载语言模型需要网络，按需授权麦克风和系统录音。

> 此版本仅使用本地临时签名，尚未获得 Apple 公证。macOS 可能阻止打开。请勿关闭系统安全检查；也可以选择下方的源码构建方式。

<details>
<summary>可选：从源码构建</summary>

1. 首次使用开发工具，在「终端」运行 `xcode-select --install`，等待安装完成。如果已有支持 macOS 26 SDK 的命令行工具或 Xcode，可跳过。不需要 Homebrew 或付费开发者账号。
2. 确认信任本仓库后，在「终端」粘贴下面这一行，等待编译完成：

```sh
(cd "$(mktemp -d)" && git clone --depth 1 --branch v0.1.6 https://github.com/jilin1005/Talkin.git && zsh Talkin/scripts/install.sh && open "$HOME/Applications/Talkin.app")
```

也可以[下载 v0.1.6 源码 ZIP](https://github.com/jilin1005/Talkin/archive/refs/tags/v0.1.6.zip)，解压后在该文件夹的终端运行 `zsh scripts/install.sh`。脚本安装到 `~/Applications/Talkin.app`，不会覆盖旧版本。

</details>

## 浮窗与授权

<img src="Resources/Brand/overlay-paper.png" alt="宣纸主题下的双语浮窗示例" width="740">

- **移动浮窗（v0.1.4 起）**：按住语言选择和麦克风之间的横条或两侧留白拖动。紧凑模式下也可以直接拖字幕。窗口位置自动保存。
- 点击浮窗顶部的调色板，或打开「设置 → 字幕」，可切换墨夜、宣纸、深海、松林、丁香五种主题，调整字号、背景不透明度、圆角（0–32 pt），或隐藏原文。普通和紧凑模式共用外观，修改立即生效并自动保存。
- **已授权但看不到对方字幕？** 打开「系统设置 → 隐私与安全性 → 屏幕与系统录音」，确认授权的是已安装的 Talkin，而不是磁盘映像或旧副本。若开关已打开，点浮窗的「重新打开 Talkin」，再手动开始同传。临时签名的应用升级后，macOS 可能要求重新确认。请勿重置整机隐私权限。
- 权限未生效、系统拒绝采集或你手动停止录制时，Talkin 不会在后台反复请求。短暂的采集服务中断最多自动重试三次。终端直接运行 `talkin run` 时，系统可能检查终端的授权，而不是应用的授权。

## 菜单栏与全局快捷键（v0.1.5 起）

<img src="Resources/Brand/menu-preview.gif" alt="左侧是待机图标，右侧是同传时的翻书动画" width="216">

待机时显示「T × 文」，同传开启后变成捧书的小人。识别语音或播报时翻页，安静时保持静止。若在 macOS 中开启「减少动态效果」，同传时只显示静态捧书图标。

从菜单栏打开「快捷键…」，或进入「设置 → 快捷键」。全局快捷键默认关闭，开启后只要 Talkin 在运行，就可以在浏览器等其他应用中操作。关闭快捷键不影响菜单栏操作。

| 默认组合 | 操作 |
| --- | --- |
| ⌃⌥S | 开始同传 / 结束并保存记录 |
| ⌃⌥L | 显示 / 隐藏字幕窗，不中断同传 |
| ⌃⌥M | 开关「翻译我的话」，不等于静音麦克风 |
| ⌃⌥C | 切换紧凑模式 |
| ⌃⌥K | 清空已显示的字幕和输入框，保留会话记录 |
| ⌃⌥R | 交换「对方说」与「我说」 |
| ⌃⌥1 / ⌃⌥2 | 应用语言预设，初始为英语（美国）→ 中文、日语 → 中文 |

⌃ 是 Control，⌥ 是 Option。点击右侧的按键，再按至少两个修饰键（⌃、⌥、⇧、⌘）和一个字母、数字、常用标点或空格。Esc 取消，Delete 清除。若显示橙色警告，换一个未占用的组合。两个语言预设可分别修改双方语言，修改自动保存。

## 相比原版的变化

- **减少静音刷屏**：使用 Apple SpeechDetector 检测人声。对「あ、啊、嗯、uh」等短时间连续重复的语气词去重，不直接屏蔽单字回答。
- **通话中切语言**：点击字幕窗顶部的 `英 → 中`，修改「对方说」「我说」或交换语言。菜单栏和设置页也能切换。新模型准备好后才替换旧模型，保留历史字幕，停止旧语言的待播语音。缺模型时保持原语言。
- **按对方语言选择音色**：默认优先常规系统语音，过滤 Wobble 等趣味音色。v0.1.6 起，普通话也能选择台湾地区的中文音色，经典合成音单独列出。按语言记住选择，下一句生效。
- **默认只送译文**：不混入自己的原声。需要混合输出时，在「设置 → 语言与声音」开启原声，下次开始时生效。
- **字幕窗快捷操作**：可直接开始同传，点橡皮擦清空已显示的字幕和输入框。清屏不会删除本地会话记录。

## 使用 Chrome / OmeTV

1. 打开 Talkin，在使用引导里选语言、下载模型，按需授权麦克风和「屏幕与系统录音」。建议提前下载常用的语言组合。
2. 在菜单栏选择「只听 → Google Chrome」，避免其他应用的声音进入字幕。该选项针对整个应用，不是单个标签页。
3. **只想练口语**：浏览器继续使用真实麦克风，关闭「翻译我的话」，自己开口回答。
4. **想让对方听译文**：安装 [BlackHole 2ch](https://github.com/ExistentialAudio/BlackHole)（`brew install --cask blackhole-2ch`），把浏览器的麦克风选为 BlackHole 2ch，扬声器保持耳机。Talkin 的输入选真实麦克风，译文输出选 BlackHole 2ch。刷新通话页面后开始同传。
5. 在「语言与声音」里试听。若只有标准音色，在「系统设置 → 辅助功能 → 朗读与语音」中下载增强或优质声音，再返回 Talkin。可用音色取决于系统、语言和已下载的语音包。

> 关闭「翻译我的话」不会自动打开原声直通。如果浏览器使用虚拟麦克风且原声直通关闭，对方不会听到你说话。需要直接说话时请切回真实麦克风。

### 有字幕，但对方听不到译文？

例如你说中文、对方说英语：Talkin 把你的中文语音或文字翻成英文，读到 BlackHole；浏览器必须把 BlackHole 当作麦克风，才能接到这段声音。

| 在哪里设置 | 选择什么 |
| --- | --- |
| Talkin → 设置 → 语言与声音 | 我说：中文（普通话）；对方说：英语；开启「翻译我的话」 |
| Talkin 的麦克风 / 译文送到 | 真实麦克风 / BlackHole 2ch。关闭原声，回声保护选自动。v0.1.6 可点「使用推荐设备」 |
| Chrome → 设置 → 隐私和安全 → 网站设置 → 麦克风 | 选 BlackHole 2ch。如果通话网页有自己的设备选择，也选 BlackHole 2ch，允许网站使用麦克风并取消静音 |
| 通话软件和 Mac 的扬声器 | 选耳机或内建扬声器，不要选 BlackHole |

修改后刷新通话网页，结束并重新开始同传。v0.1.6 起可点浮窗上的音频状态打开设置。确认正在读取 BlackHole 的是你的通话应用，再打字发送一句。未接入时默认不播报，接入后请手动重发。显示「已播放到 BlackHole」只代表本机输出完成；请再看通话软件的输入电平或让对方确认。「本机试听」不是通话测试。

## 本地数据

会话文字记录位于 `~/Library/Application Support/Talkin/sessions/`，不保存通话录音。请先征得通话参与者同意，尤其是在保存、分享或导出对话前。切换语言不等于开启新会话，想分开记录请结束后重新开始。

## 命令行与验证

DMG 安装后如需在当前终端中使用命令行，执行以下命令。源码安装时请将 `/Applications` 换成 `$HOME/Applications`。

```sh
export PATH="/Applications/Talkin.app/Contents/MacOS:$PATH"
talkin doctor
talkin langs
talkin start --remote-lang en-US --my-lang zh-CN --app Chrome
talkin switch ja-JP zh-CN
talkin status
talkin stop
```

`switch` 提交切换请求；用 `status` 中的 `remoteLanguage`、`myLanguage` 和 `languageError` 确认结果。运行 `talkin --help` 查看文件转录、TTS、导出和 MCP 等命令。

构建后运行 `scripts/check-talkin.sh`。需要 `ffmpeg` 以及英、中、日语模型。脚本使用合成音频和独立临时目录，检查静音、噪声、短回答、音色过滤和会话内切换；不读取真实麦克风，不向虚拟麦克风播音。实际通话中的噪声、延迟和音质仍取决于设备和环境。

`scripts/check-ui.sh` 使用模拟错误验证采集重试策略，用示例对话验证外观、拖动、位置保存，以及持续更新字幕时两侧语言菜单的稳定性和选项响应。预览保存在 `.build/ui-check/`，不请求真实录屏授权。

## 维护者：分发应用包

运行 `scripts/build-dmg.sh` 生成 `dist/Talkin-<版本>-arm64.dmg` 和 SHA-256 校验文件。脚本会将磁盘映像挂载为只读，验证应用签名、版本、图标和「应用程序」快捷方式。未配置公证时，这些检查不代表 Gatekeeper 会放行。

如需 [Developer ID 签名和 Apple 公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)，先通过 `xcrun notarytool store-credentials` 在钥匙串中保存凭据。将 `SIGN_IDENTITY` 和 `NOTARY_PROFILE` 分别设为签名身份全名和钥匙串配置名称，再运行 `scripts/build-dmg.sh`。此模式会依次签名和公证应用与磁盘映像，不会自动上传到 GitHub。

# Talkin

macOS 菜单栏双向同传工具。对方说外语，你看双语字幕；你说中文，Talkin 把译文读进虚拟麦克风。也可以只看字幕，自己开口回答。

基于 [zhitongblog / Hushpiece（耳语同传）](https://github.com/zhitongblog/hushpiece/tree/v1.1.0) 二次开发。感谢原作者 xiangdong li 提供的本地同传、音频路由和字幕实现。Talkin 独立维护，沿用 [MIT 许可证](LICENSE)，不是原作官方版本。

## 安装

适用于 Apple 芯片 Mac，macOS 26 或更高版本。**当前提供源码安装，不提供已通过 Apple 公证的双击安装包。** 旧版 `Talkin-0.1.0-arm64.zip` 是临时签名的测试包，如果系统提示无法验证，请勿关闭安全检查，改用下面的方式。

1. 首次使用开发工具，在「终端」运行 `xcode-select --install`，等待安装完成。如果已有支持 macOS 26 SDK 的命令行工具或 Xcode，可跳过。不需要 Homebrew 或付费开发者账号。
2. 确认信任本仓库后，在「终端」粘贴下面这一行，等待编译完成：

```sh
(cd "$(mktemp -d)" && git clone --depth 1 --branch v0.1.1 https://github.com/jilin1005/Talkin.git && zsh Talkin/scripts/install.sh && open "$HOME/Applications/Talkin.app")
```

也可以[下载 v0.1.1 源码 ZIP](https://github.com/jilin1005/Talkin/archive/refs/tags/v0.1.1.zip)，解压后在该文件夹的终端运行 `zsh scripts/install.sh`。安装脚本只在本机编译、检查本地签名并复制应用，不会更改系统安全设置。升级前先退出 Talkin，将原来的 `Talkin.app` 移到废纸篓；设置和会话记录不在应用包内。

安装后在访达按 `⌘⇧G`，输入 `~/Applications`，打开 Talkin。它在屏幕右上角的菜单栏运行。首次下载语言模型需要网络，麦克风和系统录音的授权提示属于正常现象。识别、翻译和合成使用 Apple 本机框架，无需 API Key。

## 相比原版的变化

- **减少静音刷屏**：使用 Apple SpeechDetector 检测人声。对「あ、啊、嗯、uh」等短时间连续重复的语气词去重，不直接屏蔽单字回答。
- **通话中切语言**：点击字幕窗顶部的 `英 → 中`，修改「对方说」「我说」或交换语言。菜单栏和设置页也能切换。新模型准备好后才替换旧模型，保留历史字幕，停止旧语言的待播语音。缺模型时保持原语言。
- **精简音色**：过滤 Wobble 等趣味音色和老式合成音，优先使用已安装的高质量声音。按语言记住音色 ID，试听和实际播报共用同一套选择逻辑。选择后下一句生效。
- **默认只送译文**：不混入自己的原声。需要混合输出时，在「设置 → 语言与声音」开启原声，下次开始时生效。
- **字幕窗快捷操作**：可直接开始同传，点橡皮擦清空已显示的字幕和输入框。清屏不会删除本地会话记录。

## 使用 Chrome / OmeTV

1. 打开 Talkin，在使用引导里选语言、下载模型，按需授权麦克风和「屏幕与系统录音」。建议提前下载常用的语言组合。
2. 在菜单栏选择「只听 → Google Chrome」，避免其他应用的声音进入字幕。该选项针对整个应用，不是单个标签页。
3. **只想练口语**：浏览器继续使用真实麦克风，关闭「翻译我的话」，自己开口回答。
4. **想让对方听译文**：安装 [BlackHole 2ch](https://github.com/ExistentialAudio/BlackHole)（`brew install --cask blackhole-2ch`），把浏览器的麦克风选为 BlackHole 2ch，扬声器保持耳机。Talkin 的输入选真实麦克风，译文输出选 BlackHole 2ch。刷新通话页面后开始同传。
5. 在「语言与声音」里试听。若只有标准音色，在「系统设置 → 辅助功能 → 朗读与语音」中下载增强或优质声音，再返回 Talkin。可用音色取决于系统、语言和已下载的语音包。

> 关闭「翻译我的话」不会自动打开原声直通。如果浏览器使用虚拟麦克风且原声直通关闭，对方不会听到你说话。需要直接说话时请切回真实麦克风。

## 本地数据

会话文字记录位于 `~/Library/Application Support/Talkin/sessions/`，不保存通话录音。请先征得通话参与者同意，尤其是在保存、分享或导出对话前。切换语言不等于开启新会话，想分开记录请结束后重新开始。

## 命令行与验证

安装脚本不修改 `PATH`。如需在当前终端中使用命令行：

```sh
export PATH="$HOME/Applications/Talkin.app/Contents/MacOS:$PATH"
talkin doctor
talkin langs
talkin start --remote-lang en-US --my-lang zh-CN --app Chrome
talkin switch ja-JP zh-CN
talkin status
talkin stop
```

`switch` 提交切换请求；用 `status` 中的 `remoteLanguage`、`myLanguage` 和 `languageError` 确认结果。运行 `talkin --help` 查看文件转录、TTS、导出和 MCP 等命令。

构建后运行 `scripts/check-talkin.sh`。需要 `ffmpeg` 以及英、中、日语模型。脚本使用合成音频和独立临时目录，检查静音、噪声、短回答、音色过滤和会话内切换；不读取真实麦克风，不向虚拟麦克风播音。实际通话中的噪声、延迟和音质仍取决于设备和环境。

## 维护者：分发应用包

本地 `scripts/build-app.sh` 生成的临时签名应用只用于开发。向其他 Mac 分发二进制文件时，需要 [Developer ID Application 证书和 Apple 公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。在钥匙串配置签名身份，通过 `xcrun notarytool store-credentials` 交互式保存公证凭据。将 `SIGN_IDENTITY` 设为完整的签名身份名称、`NOTARY_PROFILE` 设为钥匙串配置名称，然后运行 `scripts/notarize.sh`。

脚本会将签名应用提交给 Apple，获批后附加公证票据，重新打包并解压核验。仅在签名、票据、分发策略与 Gatekeeper 检查全部通过后，才输出 `dist/Talkin-<版本>-macOS.zip` 和校验文件，脚本不会自动上传到 GitHub。

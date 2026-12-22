# Talkin

macOS 菜单栏双向同传工具。对方说外语，你看双语字幕；你说中文，Talkin 把译文读进虚拟麦克风。也可以只看字幕，自己开口回答。

基于 [zhitongblog / Hushpiece（耳语同传）](https://github.com/zhitongblog/hushpiece/tree/v1.1.0) 二次开发。感谢原作者 xiangdong li 提供的本地同传、音频路由和字幕实现。Talkin 独立维护，沿用 [MIT 许可证](LICENSE)，不是原作官方版本。

## 相比原版的变化

- **减少静音刷屏**：使用 Apple SpeechDetector 检测人声。对「あ、啊、嗯、uh」等短时间连续重复的语气词去重，不直接屏蔽单字回答。
- **通话中切语言**：点击字幕窗顶部的 `英 → 中`，修改「对方说」「我说」或交换语言。菜单栏和设置页也能切换。新模型准备好后才替换旧模型，保留历史字幕，停止旧语言的待播语音。缺模型时保持原语言。
- **精简音色**：过滤 Wobble 等趣味音色和老式合成音，优先使用已安装的高质量声音。按语言记住音色 ID，试听和实际播报共用同一套选择逻辑。选择后下一句生效。
- **默认只送译文**：不混入自己的原声。需要混合输出时，在「设置 → 语言与声音」开启原声，下次开始时生效。
- **字幕窗快捷操作**：可直接开始同传，点橡皮擦清空已显示的字幕和输入框。清屏不会删除本地会话记录。

## 安装

需要 Apple Silicon Mac、macOS 26 或更新版本。模型首次下载需要网络。语音识别、翻译和合成使用 Apple 本机框架，无需 API Key。

从 [GitHub Releases](https://github.com/jilin1005/Talkin/releases/latest) 下载应用压缩包。当前构建使用本地临时签名，未经过 Apple 公证，macOS 可能阻止打开。推荐从源码构建，需要支持 macOS 26 SDK 的 Xcode 或 Command Line Tools：

```sh
git clone https://github.com/jilin1005/Talkin.git
cd Talkin
scripts/build-app.sh
open dist/Talkin.app
```

将 `dist/Talkin.app` 拖到「应用程序」即可。也可以运行 `scripts/install.sh` 安装到 `/Applications` 并建立 `talkin` 命令链接。Talkin 与 Hushpiece 的应用标识、设置和记录目录相互独立。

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

```sh
talkin doctor
talkin langs
talkin start --remote-lang en-US --my-lang zh-CN --app Chrome
talkin switch ja-JP zh-CN
talkin status
talkin stop
```

`switch` 提交切换请求；用 `status` 中的 `remoteLanguage`、`myLanguage` 和 `languageError` 确认结果。运行 `talkin --help` 查看文件转录、TTS、导出和 MCP 等命令。

构建后运行 `scripts/check-talkin.sh`。需要 `ffmpeg` 以及英、中、日语模型。脚本使用合成音频和独立临时目录，检查静音、噪声、短回答、音色过滤和会话内切换；不读取真实麦克风，不向虚拟麦克风播音。实际通话中的噪声、延迟和音质仍取决于设备和环境。

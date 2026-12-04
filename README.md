# 听笺

当前基线：**v0（第一版）**，应用内部版本号 `0.1.0`。后续功能从这个基线继续迭代。

原生 macOS 录音转写应用，以 SwiftUI 编写。拖入本地录音，使用你自己安装的豆包输入法端侧大模型识别，导出普通 TXT 和带时间轴的 TXT。

## 使用

1. 打开 `dist/听笺.app`。也可以把应用拖到“应用程序”文件夹。
2. 应用启动时自动扫描豆包输入法安装位置和已下载的语音模型；可在设置中查看路径、大小、当前选用状态及兼容性，也可重新检测。
3. 将录音拖入窗口，或按 `⌘O` 选择文件。可一次添加多个录音。
4. 点击“开始转写”。首次使用会自动校验本机豆包安装并生成独立引擎缓存。
5. 识别完成后，两份 TXT 自动保存到本机。点击“导出两份 TXT”可选择输出文件夹；也可分别另存为、复制或在访达中显示。

支持系统可解码的 M4A、MP3、WAV、AAC、AIFF、CAF、FLAC，以及包含音轨的 MP4、MOV。文件必须完整且未受 DRM 保护。队列顺序处理，支持停止；停止后保留已识别的段落，重新转写会从头开始。

## 当前兼容范围

- Apple Silicon Mac（arm64），界面最低 macOS 14；豆包引擎的更低系统兼容性尚未测试。本次已在这台 Mac 上运行验证。
- 豆包输入法 **1.1.2**，应用二进制 SHA-256：`1debadcc0d34b97363d92f52a1389ddef170c72d75c501d256057f821a334a78`。
- 离线大模型 **acllm_pro_model_mac 1.5**，文件 SHA-256：`b9dc01cefd64d493a6dfdb326bd7ed83082ed0e441000fe28096b5d2def2a4fc`。

应用会拒绝未适配的程序／模型，避免将固定函数地址应用到其他版本。首次使用需要本机已安装对应豆包输入法并下载离线大模型。准备好后使用缓存，不要求输入法启动；更新豆包后已生成的缓存仍保留。不会修改豆包原安装，也不会从网络下载模型。

此应用独立开发，未获豆包官方背书。转写仍可能出现术语、同音字和中英混说错误，输出是机器初稿；时间轴为引擎完成识别的段落级时间，不是逐字对齐。不提供说话人分离。

## 本地文件

`~/Library/Application Support/TingJian/`

- `Engine-v1/`：本机生成的运行库、依赖与重封装模型，约 1.7 GB。
- `Recordings/<任务ID>/`：两种 TXT、诊断日志。
- `history.json`：录音路径、状态和已完成的文字段落。

识别子进程通过 macOS `sandbox-exec` 禁止网络访问。临时音频在处理结束或正常取消后删除；识别日志可能包含转写文字。强制结束进程可能留下临时文件。移除列表记录不会删除原录音或输出目录。

## 构建与运行

需要 Xcode Command Line Tools / Xcode 的 Swift 6 工具链及 macOS SDK，无额外 Python、Node 或 ffmpeg 依赖。

```sh
./script/build_and_run.sh           # 编译、打包并打开
./script/build_and_run.sh --verify  # 同上，并验证应用进程
./script/build_and_run.sh --build-only
swift test
```

通过系统 `afconvert` 转换成 16 kHz 单声道 PCM，再调用本地识别 helper。SwiftPM 的 GUI 产品必须打包成 `.app` 启动，不能只用 `swift run` 替代。Codex Run 按钮已配置。

## 结构

- `Sources/TingJian/`：SwiftUI 界面、历史记录、任务队列、进程管理、音频转换与导出。
- `Sources/TranscriptCore/`：识别协议解析、最终结果去重与时间戳格式化。
- `Engine/setup.mm`：仅对哈希验证通过的安装创建本地副本、准备运行库与模型缓存。
- `Engine/recognize.mm`：独立进程直接调用已验证版本的豆包识别引擎。
- `Tests/TranscriptCoreTests/`：临时结果过滤、最终结果去重、时间轴格式与异常输入测试。
- `script/build_and_run.sh`：统一构建、签名与启动脚本。

## 第三方说明

引擎适配思路与 helper 基于 [shelly-tang/doubao-offline-asr](https://github.com/shelly-tang/doubao-offline-asr) 的 MIT 研究代码，并针对本机 1.1.2 / pro 1.5 版本重做模型封装适配。原许可证见 `Engine/THIRD-PARTY-LICENSE.txt`。

源代码和应用不附带豆包权重或私有运行库；这些资源仅从使用者自己的安装在本机生成。研究代码的 MIT 许可证不覆盖豆包权重、私有库、商标或衍生资源，不应将本机生成的缓存作为开源模型发布。

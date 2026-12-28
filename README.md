# LanSend

把「选文件 → 等对方接收」的局域网互传，改成**像微信一样按设备聊天**：桌面端与安卓端互通，文字和文件混排，同一个 Wi-Fi 下直传，不经过任何服务器。

- **桌面端**：Rust + Tauri 2 + React/HeroUI（Windows，NSIS 安装包）
- **安卓端**：Flutter（基于 [LocalSend](https://github.com/localsend/localsend) 1.19.1 二次开发，应用名 LanShare，`com.lanshare.app`）
- **协议**：LocalSend Protocol v2.2 兼容（双向 TLS 自签证书 + 证书指纹固定 + UDP 组播发现，端口 53317）

## 预览

| 深色 · 会话页（含传输任务坞） | 浅色 · 设备即会话，点开就聊 |
| --- | --- |
| <img src="docs/ui-android-dark.jpg" width="320" /> | <img src="docs/ui-android-light.jpg" width="320" /> |

## 下载

都在 [Releases](https://github.com/dekaron9989-code/LanSend/releases)：

- **Windows 1.7.2**：`LanSend_1.7.2_x64-setup.exe`（NSIS 安装包，放在 [当前稳定版 Release](https://github.com/dekaron9989-code/LanSend/releases/tag/v1.7.2) 的 Assets 中）
- **安卓 1.7.5**：按 CPU 架构分包，只装对应自己机型的那一个即可（[Release](https://github.com/dekaron9989-code/LanSend/releases/tag/v1.7.2)）
  - `LanShare-1.7.5-arm64-v8a.apk` — 47.1 MB，绝大多数手机
  - `LanShare-1.7.5-armeabi-v7a.apk` — 39.8 MB，老 32 位设备
  - `LanShare-1.7.5-x86_64.apk` — 49.5 MB，模拟器 / x86 平板

Windows 与 Android 共四个安装包统一放在同一个 [v1.7.2 Release](https://github.com/dekaron9989-code/LanSend/releases/tag/v1.7.2) 中；Release 标签对应桌面端版本，Android 资产版本为 1.7.5。SHA-256 与修复说明写在该 Release 正文中。Windows 安装包未做商业代码签名；Android 三包使用同一发布证书签名，可覆盖升级旧版。

## 目录

```
desktop/   桌面端源码（Tauri 2 + Rust 后端 + React 界面）
android/   安卓端源码（LocalSend 1.19.1 的二次开发分支，只保留 Android 目标）
```

## 功能

| | 桌面端 | 安卓端 |
| --- | --- | --- |
| 聊天式会话（文字 + 文件混排） | ✅ | ✅ |
| 局域网自动发现 / 手动 IP / 6 位连接码 | ✅ | ✅ |
| 跨网段 TCP 扫描 | ✅ | ✅ |
| 拖拽 / 粘贴文件即发送 | ✅ | — |
| 图片直接预览，双击用系统看图器打开 | ✅ | ✅ |
| 断点续传（`.part` + Range） | ✅ 桌面端之间 | —（上游 core 暂不解析 offsets） |
| 失败单条重试 | ✅ | ✅ |
| 离线设备保留（显示上次在线时间） | ✅ | — |
| 只能运行一个实例 | ✅ | — |
| 按品牌显示设备图标 | ✅ | — |
| 深色/浅色主题、托盘、开机自启 | ✅ | ✅ |
| 接收 PIN 码（新 PIN 6–8 位数字，失败限速） | ✅ | 原生支持 |
| 自动接收三态：关闭 / 仅信任设备 / 全部设备 | ✅ 1.6.0 | — |
| 进度行显示速度与剩余时间 | ✅ 1.6.0 | — |
| 文件校验和（SHA-256，收发双向核对） | ✅ 1.7.0 | ✅ 1.2.0（设置里一个开关管收发） |
| 任务栏进度条（传输/接收时实时显示） | ✅ 1.7.0 | — |
| 自动检查更新（GitHub 官方 HTTPS + SHA-256 校验） | ✅ | — |
| 附近设备双列卡片 + 会话页图片缩略图 | — | ✅ 1.2.0 |
| 扫描面板实时进度（百分比 / 已探测 N/254 / 已用时） | ✅ | ✅ 1.2.0 |
| 手动连接四步诊断（本机网络 → 端口 → 握手 → 识别） | ✅ | ✅ 1.2.0 |
| 接收请求居中卡片（自绘，不整页接管） | ✅ | ✅ 1.2.0 |
| 系统「分享到 LanSend」直接落会话页发送 | — | ✅ 1.2.0 |
| 修复：SAF 目录里收到的图片打开提示「文件位置无效」 | — | ✅ 1.2.0 |
| 新版首页：渐变本机地址卡 + 三数据格 + 单列设备卡 | — | ✅ 1.3.0 |
| 设置页重排：主题胶囊分段（跟随/浅色/深色）+ 一键复制本机地址 + 传输三开关 | — | ✅ 1.3.0 |
| 会话页时间分隔（超 5 分钟插时间条）+ 底部导航单层毛玻璃 | — | ✅ 1.3.0 |
| 底部导航：一条紧凑文字行（会话 / 接收 / 设置），无大胶囊、无图标块，选中项用强调色 | — | ✅ 1.4.1 |
| 传输态任务坞：整宽渐变细进度线 + 玻璃胶囊（进度环 / 文件名 / 速度剩余 / 取消），浮在文字行上方 | — | ✅ 1.4.1 |
| 底部留白按「坞 + 导航行」最高态计算，设置页底部卡片不再被压住 | — | ✅ 1.4.1 |
| 主题包切换：紫罗兰 / 青蓝 / 琥珀 / 石墨，每包自带明暗两版 | — | ✅ 1.4.0 |

## 当前版本修复（桌面端 1.7.2 / 安卓端 1.7.5）

- **修复电脑连续发文件到 Android 时旧气泡被覆盖**：LocalSend 的 fileId 只在单个会话内唯一，桌面每条消息都会重新从 `1` 开始编号。Android 来件气泡 ID 改为同时包含 `sessionId` 与 `fileId`，同一文件的“接收中 → 已完成/失败”仍原地更新，但下一轮文件的 `1` 不会再替换上一轮。接收历史 entry ID 也改为 `sessionId/fileId`。
- **修复电脑向 Android 发文字被误报为“不是 LanSend 客户端，已按 txt 文件发送”**：Android LanShare 通过标准 LocalSend 单文件 `preview` 自动识别并内联显示为原生文字气泡，桌面继续走该兼容通道并移除了误导性提示。超过内联限制的长文本仍按普通 `.txt` 文件传输。

## 第一轮稳定性修复（桌面端 1.7.1 / 安卓端 1.7.4）

- **桌面端真正启用双向 TLS 与证书指纹固定**：服务端校验客户端自签证书，HTTP 层把证书指纹绑定到设备身份；出站请求固定对端指纹，收藏信任不再能靠自报指纹冒充。协议版本统一为 `2.2`，校验失败返回 `422`，忙碌返回 `409`。
- **修复“对方手动接收必超时”**：等待确认改用最长 5 分钟的专用请求，不再受 5 秒连接探测超时影响。
- **重写上传完整性校验**：Range 必须等于服务器测得的 `.part` 偏移；流式写入严格限制在声明大小内；校验实际文件长度、原子 rename 与 SHA-256；并发会话预留独立目标路径；临时文件绑定发送方、文件名、大小与哈希后才能续传。
- **加固更新与持久化**：移除第三方更新镜像和无效证书接受，只允许 GitHub 官方 HTTPS 资产并强制核对 GitHub 发布的 SHA-256；限制安装包文件名和临时目录；聊天清空/删除立即落盘，节流写盘补写最后修改，设置/历史/设备文件改为原子写入。
- **删除遗留剪贴板网络入口**，PIN 增加每 IP 失败限速；新 PIN 只能设为 6–8 位数字，界面不再默认启用 `1234`、不明文回显或吞掉错误。
- **桌面 UI 修复**：弹窗不再反复抢焦点，中文输入法选词回车不误发送；多个接收请求排队显示；接收图片落盘后才加载缩略图并可恢复失败占位；修复文字/进度/侧栏状态、用户上翻历史被强制拉底、双击重复打开文件、Toast 长错误溢出等问题。
- **安卓端修复 SAF 通道名不一致**：`MainActivity` 同时注册新旧两个 MethodChannel，系统选择器文件、校验哈希、自定义 SAF 接收目录与媒体扫描恢复可用。
- **删除安卓两个“伪造成功”的 watchdog**：进度到 100% 后只等 Rust 实际 flush、截断、时间戳和校验结果；传输失败不会再被提前标成已接收。
- **安卓发送结果按文件归属**：普通文件收到 204/空选择判失败，部分接收只标记成功文件，本地取消不再算已送达；聊天发送串行化，附件在发送中禁用。
- **安卓连接与状态修复**：手动/扫码握手成功即视为可达，聊天发送改用实时设备快照；修改端口/HTTPS/校验/别名后真正重启接收服务；冷启动先加载再保存，进程被杀后的出站“发送中”恢复为可重试失败；SAF 附件可重试，离线分享不再被清空。
- **安卓界面与构建修复**：底部导航/任务坞计入系统安全区；手动连接弹层可滚动且不再重复叠加键盘 inset；接收卡在拒绝/返回后自动退出，支持安全区滚动；出站文字与按钮改用主题前景色并加深过亮渐变；非像素主题不再常驻运行纸屑 Ticker；仓库默认 ABI 改回 `arm64-v8a`。

### 第二轮收尾修复

- **桌面 PIN 原地验证**：文字/文件/标准客户端 txt 回退与单条重试都复用原消息 ID；PIN 错误时输入框保留并就地提示，不再每输错一次就新增一条失败气泡，验证成功直接把原气泡转为已发送。
- **桌面退出与自启**：托盘退出和安装更新前会同步落盘设置、历史与设备列表；开机自启注册为 `--hidden`，启动时窗口保持隐藏只驻留托盘；写入自启项失败会报错并保留原设置。
- **桌面子网扫描与设置**：关闭扫描面板会停止后台扫描，事件监听可正确解绑；校验 /24 前缀、单 IP 和端口范围；诊断可从 `linsend://` 链接或 `IP:端口` 中取目标；设置文案明确“打开设置时检查更新”和实际 SHA-256 校验行为。
- **安卓运行时版本与来件打开**：帮助、设置和诊断统一读取 `package_info_plus` 的运行时版本；保存到图库后通过 MediaStore 取回稳定 `content://` URI（重名自动编号也取最新一条），查询失败则保留缓存路径兜底，聊天可直接打开。
- **安卓 SAF/相册缩略图与旧 URI 恢复**：`content://` 图片改用 ContentUriImage 并降采样解码；打开前向 ContentResolver 验证可读性，失效后才会触发按原保存目录搜索；已完成出站文件也可点开，发送中/失败的入站半成品仍禁止打开。
- **安卓发送与保存可靠性**：任务坞排除 skipped 文件字节，部分接收可到 100%；单文件重试重置进度；同一接收会话内不同文件并发同名时同步预留目标路径；扫码关闭即停，预览流启动失败显示错误而不是伪装正在扫描。
- **安卓大字体与动效**：按钮、输入框、任务坞改最小高度；聊天顶栏随字体缩放增高；主题选择网格按字体/宽度自动减列；未知进度在允许动效时真实往返，减少动效时保持空白而非固定 40%；出站文件气泡显示实际逐文件进度；主题与动效配置写入串行化，避免互相覆盖。

## 构建

### 桌面端

需要 Rust（stable）、Node 18+、MSVC 工具链。

```powershell
cd desktop
npm install
npm run tauri build
# 产物：src-tauri/target/release/LanSend.exe
#       src-tauri/target/release/bundle/nsis/LanSend_<version>_x64-setup.exe
```

### 安卓端

需要 JDK 17、Flutter 3.x、Android SDK、Rust（`cargo-ndk` / `flutter_rust_bridge`）。

```powershell
cd android/app
flutter pub get
flutter build apk --release --target-platform android-arm64
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

仓库默认 `targetAbi=arm64-v8a`。发布其它架构时，在 `android/app/android/gradle.properties` 中把 `targetAbi` 改成 `armeabi-v7a` 或 `x86_64`，并搭配对应的 `--target-platform` 构建；出包后请检查 APK 内只包含目标 ABI。

签名配置在 `android/app/android/`（仓库里不含 keystore，按自己的证书填）。

## 数据目录（桌面端）

`%APPDATA%\LanSend\LinSend\`：`cert.der` / `key.der`（本机 TLS 身份，指纹即设备 id）、`settings.json`、`messages.json`、`devices.json`。
升级安装不会清空这个目录（1.5.4 起刻意避开了 NSIS 会删除的 `%APPDATA%\<bundle identifier>` 路径）。

## 许可

本项目由两部分组成，分别采用不同许可：

| 目录 | 许可 | 说明 |
| --- | --- | --- |
| `android/` | Apache License 2.0 | 基于 [LocalSend](https://github.com/localsend/localsend) 1.19.1 二次开发（衍生作品），按 Apache-2.0 第 4 条保留原许可与版权声明，修改说明见根目录 `NOTICE` 与 `android/NOTICE` |
| `desktop/` | MIT | 原创桌面端，见 `desktop/LICENSE` |

仓库根目录的 `LICENSE`（Apache-2.0）与 `NOTICE` 面向整个仓库：因为安卓端是 LocalSend 的衍生作品，整仓库默认以 Apache-2.0 对外提供，桌面端源码则另行以 MIT 提供。**二次分发时请一并保留 `NOTICE` 中的上游署名与修改说明**，以及在应用中保留「Powered by LocalSend」一类的归属信息。

LanSend 与 LocalSend 官方无隶属关系；「LocalSend」是其各自权利人的商标。

# LanSend

基于 [LocalSend](https://github.com/localsend/localsend) 协议（Apache-2.0）做的**二次开发**桌面端：把「选文件 → 等对方接收」的传统互传，改成**像微信一样按设备聊天**，并支持**在资源管理器复制文件 → 本软件里 Ctrl+V 直接发**。

当前版本 **1.5.5**：四个体验问题的收口——① **只能开一个**：`main()` 先抢 `Global\LanSend-SingleInstance-Mutex`，抢不到就把已有窗口 `ShowWindow` + `SetForegroundWindow` 拉到前台后自己退出（不再出现两个窗口抢同一个 53317 端口）；② **离线设备看得见**：设备表落盘到 `devices.json`（同一批设备 15 秒内最多写一次盘），启动时读回并统一标成离线，侧栏分成「附近设备（在线）」和「离线设备（上次在线 时间）」两段，对方只是手机 App 没开时不会再从列表里消失；③ **图片能看能开**：开启 Tauri `assetProtocol`（`Cargo.toml` 同步加 `protocol-asset` feature），图片消息直接渲染缩略图，**单击或双击即用系统看图器打开**；所有已完成的消息都出现「打开文件」按钮（之前只给收到的消息，自己发出去的反而打不开），原文件被移动/删除时后端返回中文提示而不是静默失败；④ **手机端「文件位置无效」**：新增 `linsend/open_local.dart`，`content://` URI（安卓 13+ 系统选图器给的就是这个）直接放行、`file://` 先翻译成真实路径，真路径失效时按文件名在接收目录里兜底查找，再不行才提示「文件已不在这个位置」。UI 上顺手加了：消息气泡 160ms 轻入场上浮（尊重 `prefers-reduced-motion`）、缩略图加载后不抢用户翻历史的滚动位置。1.5.4：把数据目录从 `%APPDATA%\com.linsend.desktop\LinSend` 挪到 `%APPDATA%\LanSend\LinSend`。原来那层目录名就是 Tauri 的 bundle identifier，而 NSIS 的卸载/升级脚本会整目录删掉 `$APPDATA\<identifier>`——一升级，聊天记录、设置和**证书指纹**全没了（实测另一台机器升 1.5.2→1.5.3 后证书重新生成，手机端因此会把这台电脑当成一台新设备）。现在首次启动会把旧目录里的证书、`settings.json`、`messages.json` 一次性搬到新位置，之后再怎么覆盖安装都不会动它。1.5.3：修「两端都收到了对方的消息、两端却都标发送失败」这对方向相反的协议 bug——服务端给聊天消息回 `prepare-upload` 时只写了 `session_id: None` 并跳过序列化，等于**连 `sessionId` 字段都没有**，而 LocalSend 1.19 的 `PrepareUploadResponseDtoV2.session_id` 是非 Option 的 `String`，缺字段必解码失败（手机那侧因此判失败，但消息其实已进桌面聊天流）；同时客户端对手机应答文字消息时的 **204 No Content** 无条件 `resp.json()`，空 body 解析失败（桌面这侧判失败）。现在服务端回 `200 {"sessionId":"<uuid>","files":{}}`，客户端把 204 / 空 body 当成功、其余 2xx 手工按 `Value` 取 `sessionId`/`files`/`offsets`。另按对端品牌显示设备图标（荣耀 / 华为 / 小米 / OPPO / vivo / 三星 / 苹果 / 魅族 / 摩托罗拉，品牌主色 + 机型轮廓 + 品牌名胶囊，不复刻厂商 logo）。1.5.2：修「手机端扫描不到电脑、手动填 IP 连接也报错」。根因是 `POST /api/localsend/v2/register` 原来只回一个**空 body** 的 200，而 LocalSend 1.19 起的客户端会把这个应答反序列化成 `RegisterResponseDtoV2`；解析失败就把本机当成「不可达」，于是扫描结果是 0 台、手动连接报 `invalid HTTP version parsed`（那是 http 兜底那一跳的错误，https 那一跳其实是 JSON 解析失败，所以桌面端日志干净得可疑）。现在 `/register` 正常回 `{alias, version, deviceModel, deviceType, fingerprint, download}`。同时广播改成**每张网卡各发一份**（`IP_MULTICAST_IF`）：Windows 只按默认路由选出口，多网卡机器上广播常常只从一张网卡出去，手机不在那个网段就永远收不到。1.5.1：修「手机端明明收到了消息、桌面端却显示失败并报 `Error: error decoding response body`」——安卓端 1.1.0（LocalSend 1.19 的 Dart 侧）把消息请求 accept 0 个文件时，prepare-upload 的应答是 `{"sessionId": null, "files": {}}`，而桌面端把 `sessionId` 声明成必填 `String`，反序列化直接失败。现在 `sessionId` 允许为 null，空 files 即视为「对端已按聊天消息收下」并标记成功；我们自己的应答也照这个格式回。1.5.0：产品正式改名 **LanSend**（窗口标题、托盘菜单与 tooltip、安装包 / 快捷方式、设置页文案全部统一），图标换成新的紫渐变「L + 传送箭头」标记；设置页「关于」新增**版本号**，直接读 exe 里打包的版本（不再写死在文案里）。升级不会变成新设备：数据目录当时仍沿用 `%APPDATA%\com.linsend.desktop\LinSend`（1.5.4 起改为 `%APPDATA%\LanSend\LinSend`，旧目录自动迁移），证书指纹与聊天记录原样保留。1.4.6：`fileType` 按协议 v2.2 的写法传 **MIME**（`text/plain`、`image/png`…）并继续带 `preview`。1.4.5 曾误改成枚举名（`text`），而 LocalSend 1.19 及安卓端 1.1.0 是用 `decodeFromMime` 解码的，枚举名会被解成 `other`，结果文字消息在对端变成「待接收的 .txt 文件」并弹通知；现在双向都按 MIME 走，同时对端若是老版本发枚举名也照样识别。1.4.5 修的是本机身份改用**证书指纹**（LocalSend 1.19+ 在双向 TLS 下会拿请求里的 `info.fingerprint` 和客户端证书的 SHA-256 比对，不一致直接 403 —— 这正是「对方拒绝接收」的根因）。1.4.4 换成了 RSA-2048 自签证书（ECDSA 会被对端在握手阶段拒绝）。本机 HTTPS 证书从 ECDSA 换成 **RSA-2048 自签证书**（LocalSend 家族的标准身份格式），修掉「手机端连桌面端报 invalid HTTP version parsed / TLS 握手 CertificateUnknown」这一根因——对端只认 RSA 证书，ECDSA 会在握手阶段被拒；旧证书启动时自动轮换。

![浅色 · 聊天式收发](docs/screenshots/01-浅色-聊天式收发.png)

- 后端 / 外壳：**Rust**（Tauri 2 + 自带 HTTPS 服务 + UDP 组播发现）
- 界面：**React 18 + HeroUI + Tailwind CSS**，语义化 token + 浅/深双主题，内嵌 Inter 可变字体（离线也一致）
- 传输协议：**LocalSend Protocol v2 兼容**（HTTPS 自签证书、`/api/localsend/v2/*`），因此可以和手机端官方 LocalSend 互传
- 完全离线：只在局域网内通信，不经过任何服务器

---

## 一、需求实现对照

| 需求 | 实现情况 | 代码位置 |
| --- | --- | --- |
| 1. 以聊天形式发送文件 | 每个设备一个会话，文字 / 文件消息混排；文件卡片带实时进度，完成后可打开文件或定位到文件夹；支持拖拽文件、拖拽文件夹（递归保留目录结构） | `src/components/Chat.tsx`、`src-tauri/src/main.rs`(`cmd_send_files`) |
| 2. 粘贴文件即发送（替代剪贴板同步） | 在资源管理器里 Ctrl+C 复制文件/文件夹，回到本软件窗口直接 Ctrl+V：读系统剪贴板里的 `CF_HDROP` 绝对路径，复用发送链路推给当前会话设备；外面复制的是**文字**时仍按普通粘贴进输入框 | `src-tauri/src/main.rs`(`cmd_clipboard_files`)、`src/App.tsx`(`onPasteFiles`) |
| 3. 手动输入 IP / 扫码连接 | 「输入 IP」支持 `192.168.1.20`、`192.168.1.20:53317`、`linsend://connect?ip=…&port=…`；「二维码」按所选网卡即时生成，也可粘贴扫到的内容直接连；连上后写入手动设备，跨网段可用 | `cmd_connect`、`parse_target`、`src/components/Modals.tsx` |
| 4. 离线可用 | 无任何云依赖；发现走 UDP 组播 `224.0.0.167:53317`，传输走本机 HTTPS `53317`；断网只要同局域网即可 | `src-tauri/src/discovery.rs`、`src-tauri/src/api.rs` |
| 5. 扫描设备（跨网段） | 不记得对方 IP 时按 `/24` 网段逐 IP 探测（64 并发、600ms 超时），边扫边列在线设备，显示「正在扫描 192.168.x.N（n/254）」和进度条，可随时停止 | `cmd_scan`、`src/components/Modals.tsx`(`ScanModal`) |
| 6. 6 位连接码 | 本机随机生成 6 位码，对方在「手动连接」里输入即可连上，不用念 IP；设置里可换一个 | `cmd_connect_code`、`cmd_regenerate_code` |
| 7. 失败重试 / 断点续传 | 报价或传输失败时气泡下方出现「重试」，复用同一条消息只重发失败文件；接收端按 `.part` 残片 + `Range` 头接着写，不从头再来 | `cmd_retry_send`、`api.rs`(`find_partial`/`upload`)、`client.rs`(`upload_file`) |

额外补齐的实用项（对标「闪电藤」那类二次开发版）：接收前弹窗确认（可关）、自动接收开关、深色模式、接收目录可改、聊天记录清空/设备移除、多网卡地址选择（有线 / 无线 / 虚拟网卡）、关闭窗口收进托盘、NSIS 安装包、**按对端品牌显示设备图标**（`src/components/DeviceMark.tsx`，荣耀 / 华为 / 小米 / OPPO / vivo / 三星 / 苹果 / 魅族 / 摩托罗拉）。

---

## 二、几个使用细节

- **粘贴文件**：在资源管理器选中文件/文件夹 → `Ctrl+C` → 切回 LanSend（当前正开着某个设备会话）→ `Ctrl+V`，文件立刻进入该会话并开始发送。剪贴板里没有文件时会退回正常的文本粘贴，不会打断输入。
- **拖拽**：也可以直接把文件/文件夹拖进窗口，落点即当前会话。
- **多网卡**：设置页「局域网地址」列出全部本机 IPv4；二维码弹窗里可以点选某一块网卡，二维码和地址会立刻跟着换。跨网段或同时插了有线+无线时，选和对方同网段的那个。
- **关闭窗口**：点右上角 × 不是退出，而是收进托盘（左键托盘图标或右键菜单「显示主窗口」可拉回）；真正退出走托盘菜单「退出 LanSend」。
- **防火墙**：首次运行 Windows 会弹窗询问是否允许，务必勾选**专用网络**。若当时点了取消，对方会连不上（表现为「一直显示离线」或上传超时），需要手动放行：

  ```powershell
  New-NetFirewallRule -DisplayName "LinSend TCP 53317" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 53317 -Program "<linsend.exe 的完整路径>" -Profile Any
  New-NetFirewallRule -DisplayName "LinSend UDP 53317" -Direction Inbound -Action Allow -Protocol UDP -LocalPort 53317 -Program "<linsend.exe 的完整路径>" -Profile Any
  ```

- **接收确认**：默认**询问**（弹窗里可拒绝）。在设置里打开「自动接收文件」后，文件直接落到接收目录，不再询问。

---

## 三、界面与设计系统（v1.3 双主题）

两套主题共用一套语义 token，只换 CSS 变量，不写两套组件：

| 层 | 浅色（克制） | 深色（玻璃质感） |
| --- | --- | --- |
| canvas（侧栏/底） | `#F4F5F7` | `#0E0F13` |
| surface（会话面板） | `#FFFFFF` | `#16181F` |
| raised（卡片/输入框） | `#FAFAFB` | `#1B1E26` |
| line / line-strong | `rgba(17,24,39,.07)` / `.12` | `rgba(255,255,255,.08)` / `.14` |
| ink / ink-soft / ink-mute | `#14161D` / `#4B5162` / `#8A90A0` | `#E9EBF2` / `#B9BECC` / `#7C8290` |
| accent / accent-2 | `#5B5BF5` / `#7C6CFF` | `#8B8CF7` / `#A78BFA` |
| accent-fg（渐变上的字） | `#FFFFFF` | `#12101D` |

- **标题栏与主体同色**：保留原生窗口装饰（不自己画标题栏，Windows 的贴边/缩放/阴影都不丢），改用 DWM 重着色：Windows 11 走 `DWMWA_CAPTION_COLOR(35)` / `TEXT_COLOR(36)` / `BORDER_COLOR(34)` 精确刷成当期主题底色（浅 `#F4F5F7`、深 `#0E0F13`），Windows 10 只能 `DWMWA_USE_IMMERSIVE_DARK_MODE(20)` 切深浅。切主题时前端调 `cmd_set_titlebar` 立刻重刷，不再出现蓝色默认标题栏。
- **字体**：内嵌 Inter Variable（`woff2-variations`，352 KB）随包分发，拉丁字形与数字宽度在离线机器上也一致；中文回落到 Microsoft YaHei UI / PingFang。开启 `cv02/cv03/cv04/cv11` 与 `tabular-nums`。
- **阴影分五档**：`hair`（相当于描边级投影）、`card`、`float`（弹窗浮起）、`glow`（主色光晕）、`hi`（顶部内高光，深色玻璃感靠它）。层次不再只用 1px 实线边框表达。
- **圆角与栅格**：18 / 16 / 14 / 10 / 999，间距走 4px 网格；**字号 11–15（正文 13.5 / 行高 1.65）**，比 v1.2 整体上调约 1px，最小字号不低于 11px，浅色下 `--ink-3` 压深到 `#7D8396` 以保证小字对比度。
- **图标**：全部自绘，24×24 网格、圆头端点、主描边 1.7、局部实心点睛（不用第三方图标库，避免风格混杂）。文件类型图标按扩展名上色（图片蓝 / 视频紫 / 音频粉 / 压缩包橙 / PDF 红 / 文档青 / 表格绿）。
- **侧栏**：288px，本机头像 40px 渐变+内高光；设备行激活态 = 淡主色底 + 左侧 3px 渐变指示条 + 内描边；在线状态改成 2.5px 自绘圆点（外圈用 canvas 色做描边，避免浮边）。
- **气泡**：发出为 135° 渐变 + 6px 气泡尾巴 + 柔光；收到为主题混色（canvas 82%）+ 1px hair。文件卡 36px 图标块 + 渐变进度条；**发出气泡里的文件卡文字/图标跟随 `--accent-fg`**（深色下是深墨字，不再糊在紫底上）。空状态换成两台设备对传的 SVG 插画。
- **弹窗与菜单（v1.3 重做）**：不再用 HeroUI 的 `Modal` / `Dropdown`——它们挂载后先测量定位、还会叠全局 `backdrop-filter`，在 WebView2 上表现为「点开闪一下」。改为 `src/components/Overlay.tsx` 里的静态浮层：`createPortal` 到 body、纯 CSS 遮罩（无模糊、无入场动画、`contain: layout style paint`），Esc 与点击遮罩关闭；下拉菜单同样是绝对定位静态层 + 一层透明遮罩负责「点外部关闭」。
- **设置项开关**：整行是一个 `role="switch"` 的原生 button，命中区是整行而不是那颗 37×21 的小滑块（HeroUI `Switch` 的小尺寸命中区在 WebView2 里容易被点空）。
- **hover 细节**：气泡上的「复制」「打开文件 / 在文件夹中显示」默认隐身，`group-hover` 才浮出；按钮 hover 提主色、active 缩放 .985，时长 120–140ms。所有浮层都不做入场动画，避免闪烁。

主题开关在侧栏标题右侧（月亮/太阳），选择存 `localStorage: linsend-theme`，也可以在「设置 → 深色模式」里切；切换时同步重刷 DWM 标题栏颜色。

---

## 四、目录结构

```
new-chat-7/
├─ src/                          # 前端（React + HeroUI）
│  ├─ App.tsx                    # 装配层：状态、主题、粘贴文件、窗口事件
│  ├─ bridge.ts                  # invoke 封装 + 工具函数
│  ├─ Icons.tsx                  # 自绘图标集（不引图标库）
│  ├─ types.ts
│  ├─ index.css                  # 双主题 token / 气泡 / 内高光 / 字体
│  ├─ assets/InterVariable.woff2 # 内嵌字体
│  └─ components/
│     ├─ Sidebar.tsx             # 本机卡片 + 设备列表 + 底部按钮
│     ├─ Chat.tsx                # 会话头 / 消息流 / 输入区
│     └─ Modals.tsx              # IP 连接 / 二维码 / 接收确认 / 设置 / Toast
├─ src-tauri/                    # 后端（Rust / Tauri 2）
│  ├─ src/
│  │  ├─ main.rs                 # 入口、托盘、DWM 标题栏、剪贴板文件读取、命令注册
│  │  ├─ api.rs                  # HTTPS 服务：LocalSend v2 + linsend 扩展
│  │  ├─ client.rs               # 出站客户端（发文件 / 发文字 / 探测 /info）
│  │  ├─ discovery.rs            # UDP 组播发现与心跳
│  │  ├─ state.rs                # 共享状态（设备/会话/消息/待确认请求）
│  │  ├─ model.rs                # 数据结构与设置持久化
│  │  ├─ tls.rs                  # 自签证书生成与加载
│  │  └─ util.rs
│  ├─ Cargo.toml
│  └─ tauri.conf.json            # 窗口 1120×740（min 940×620）、bundle targets: nsis
├─ tools/                        # 调试脚本（mock 对端、UI 自动化、截图）
├─ docs/screenshots/             # 双主题截图
└─ assets/logo.png               # 图标源文件
```

---

## 五、协议与端口

| 项 | 值 |
| --- | --- |
| 发现 | UDP 组播 `224.0.0.167:53317`，3 秒一次 announce |
| 传输 | HTTPS（自签证书）默认 `53317`，被占用时自动顺延到 53318…，并在 announce 里上报实际端口 |
| 文件 | `POST /api/localsend/v2/prepare-upload` → `POST /api/localsend/v2/upload?sessionId=&fileId=&token=`，原始字节流，带 token 校验 |
| 其他 | `GET /info`、`POST /register`、`POST /cancel` |
| 本应用扩展 | `POST /api/linsend/message`（聊天文字）、`POST /api/linsend/ping`；`/api/linsend/clipboard` 端点保留但已无调用方（v1.2 起剪贴板同步下线） |

证书首次启动时生成，保存在 `%APPDATA%\com.linsend.desktop\LinSend\{cert.der,key.der}`；`settings.json` 同目录（设备名、端口、接收目录、自动接收开关、设备指纹）。默认接收目录 `%USERPROFILE%\Downloads\LinSend\<对方设备名>\`，同名文件自动加 `(1)(2)` 后缀。

粘贴文件走的是本机 Win32：`IsClipboardFormatAvailable(CF_HDROP)` → `OpenClipboard`（失败重试 6×25ms）→ `DragQueryFileW` 取绝对路径，全程不经 WebView 的 File 对象（WebView2 拿不到真实路径）。

---

## 六、构建与运行

环境：Rust（MSVC 工具链）、Node 18+、Windows 10/11（自带 WebView2）。

```powershell
npm install
npm run tauri dev          # 开发模式
npm run tauri build        # 出安装包（NSIS）+ exe
```

只想拿 exe：

```powershell
npm run build                                  # 必须先构建前端，否则 exe 里是旧资源
cd src-tauri
cargo build --release                          # 产物 target/release/linsend.exe
```

> 注意：`Cargo.toml` 里的 `default = ["custom-protocol"]` 不能去掉，否则 release exe 不内嵌前端资源，窗口会显示「localhost 拒绝连接」。
> 编译前先关掉正在运行的 `linsend.exe`，否则会报「拒绝访问 (os error 5)」。

---

## 七、真机验证记录（2026-12-25，Windows 11）

对端用 `tools/mock-peer.cjs` 模拟一台「Mock 小米手机」（HTTP 54001 + UDP announce），逐项点过：

| 场景 | 结果 |
| --- | --- |
| 自动发现 | 双向 announce/register 成功，侧栏出现在线设备，心跳正常，退出 12 秒内变离线 |
| 聊天发文字 | 输入 → 回车 → 气泡右对齐带时间和「复制」，对方 `/api/linsend/message` 收到明文 |
| 收文件 | `prepare-upload` → 弹窗「收到文件请求」→ 点接收 → 落盘 `Downloads\LinSend\Mock 小米手机\`，重名自动加后缀，气泡显示大小与「已完成」 |
| 粘贴文件发送 | 资源管理器复制 `README.md` → 窗口内 Ctrl+V → 对方立刻收到 `prepare-upload` + `upload`（11361 B），本机气泡显示 `README.md 11.1 KB · 已完成` |
| 标题栏同色 | 浅色标题栏采样 `#F4F5F7`、深色 `#0E0F13`，与 canvas 完全一致（不再是系统蓝） |
| 托盘 | 点 × 后进程存活、窗口隐藏；托盘图标 tooltip「LanSend · 局域网互传」，左键/菜单「显示主窗口」均能还原，菜单「退出 LanSend」真退出 |
| 手动 IP 连接 | 输入 `IP:端口` 后探测 `/info` + `/register`，设备行出现「手动」标签 |
| 二维码 | 弹窗生成真实二维码（`linsend://connect?ip=…&port=…`），可切换网卡，粘贴扫码内容可直接连 |
| 多网卡 | 本机 4 个 IPv4（有线/无线/两个 VMware）均列在设置与二维码弹窗中，切换后地址与二维码同步更新 |

v1.4 追加验收（同一台机器，2026-12-26）：

| 场景 | 结果 |
| --- | --- |
| 失败重试 | 杀掉 mock 后发文件 → 气泡「发送失败 + 重试」；重启 mock 点「重试」→ 后端日志 `cmd_retry_send`、`prepare-upload 200`、气泡转「已完成」，不再新开第二条消息 |
| 断点续传 | 手工造 3 MB `.part` + sidecar 后推送 8 MB 文件：`prepare-upload` 返回 `offsets:{1:3145728}`，客户端发 `Range: bytes=3145728-`，`upload 200`，落盘正好 8388608 B，sidecar 已清理 |
| 系统通知 | 对端 POST 一条文字 → Windows toast「Mock 小米手机 发来消息」，应用内也出现未读提示 |
| 连接诊断 | 手动连接里点「诊断一下」→ 地址格式 / 网段 / 端口 53317 TCP 可连 / 对端身份四步全绿，结论「一切正常」 |
| 记录落盘 | 关闭再启动，文字与文件气泡、失败状态都还在（`messages.json`） |
| 信任设备 | 点会话头星标 → 侧栏「信任」徽标；对端再推文件不再弹确认，直接落盘 |
| 扫描设备 | 扫 `192.168.6.0/24`：显示「正在扫描 192.168.6.128（128/254）」+ 进度条，254/254 结束给「没找到，换网段或手填 IP」提示；扫到在线对端可直接开会话 |
| 标题栏 | 打开设置前后同一像素采样均为 `#F4F5F7`（浅色），不再掉成非激活灰/蓝 |
| 连接码 | 对端 announce 带 `lscode=889900`，本机输入 889900 → 设备行出现「手动」标签并可直接开会话；输入错误码给中文提示「没找到这个连接码对应的设备…」 |

---

## 八、和官方 LocalSend 的关系（License）

LocalSend 是 Apache-2.0，本项目复用了它的**协议与接口语义**（未复制其 Flutter 源码），属于协议兼容的独立实现，同样以 Apache-2.0 发布，并保留对 LocalSend 的署名。若要上架分发，请保留署名与许可证文本。

---

## 九、当前边界

- 仅 Windows 桌面端（Rust + WebView2）；手机端可用官方 LocalSend 与之互传
- 二维码为「展示 + 粘贴扫码结果」模式，未内置摄像头扫码（WebView2 摄像头授权体验不稳定）
- 设备发现只覆盖 IPv4（UDP 组播），未做 IPv6 发现；也没有 CLI 与多语言
- 传输限速、文件夹断点续传（目前按单文件续传）尚未做
- 粘贴发送取的是剪贴板里的**文件/文件夹路径**；从浏览器复制的「伪文件」（只有内容没有路径）无法发送，会退回普通文本粘贴
- `/api/linsend/clipboard` 端点仍保留以兼容旧对端，但本机不再监听/广播系统剪贴板

---

## 十、1.4 → 1.6 迭代记录

### v1.6.0：接收 PIN、「仅信任设备」自动接收、速度与剩余时间

| 能力 | 落点 |
| --- | --- |
| **接收 PIN 码**：设置里开关 + 4–8 位数字，开着时对方必须在 `?pin=` 里带对才给 token；文字消息通道也校验，防止绕过 | `model.rs`(`pin`)、`api.rs`(`prepare_upload`/`recv_message`)、`cmd_set_pin` |
| 发送端遇到 401 自动弹 **需要 PIN 码** 卡片，记住本次运行内该设备的 PIN，之后直发不再问 | `client.rs`(401→中文提示)、`App.tsx`(`askPin`/`withPin`)、`Modals.tsx`(`PinModal`) |
| **自动接收三态**：关闭 / 仅信任设备 / 全部设备（互斥，改动即存盘） | `cmd_set_auto_accept_favorites`、`SettingsModal` 分段按钮 |
| 修正语义：收藏设备不再无条件自动接收，必须选中「仅信任设备」 | `api.rs`(`auto_ok`) |
| 进度行显示 **实时速度 + 剩余时间**（400ms 采样 + 指数平滑） | `Chat.tsx`(`FileRow`) |

验证（本机 192.168.4.52）：无 PIN/错 PIN 的 `prepare-upload` → `401 {"message":"PIN required"}`，对的 PIN → 正常发 token；`/api/linsend/message` 同样 401/200；模拟一个只会返回 401 的对端，客户端弹出 PIN 卡片、输入后带 `?pin=1234` 重发成功、第二条不再询问；限速对端下进度行显示 `3.1 MB · 77% · 342 KB/s · 剩 2 秒`。

### v1.4：P0 + P1 全落

| 优先级 | 能力 | 落点 |
| --- | --- | --- |
| P0 | **失败重试**：气泡显示「发送失败」+ 重试胶囊，复用同一 message id 只重发未完成的文件；源文件不在了给中文提示 | `Chat.tsx`、`cmd_retry_send` |
| P0 | **3 路并发上传**：`stream::iter(...).buffer_unordered(3)`，单个文件失败不打断其它；全部失败才把消息标记失败 | `main.rs`(`send_files_inner`) |
| P0 | **十进制体积**：31 B / 8.4 MB / 1.2 GB，≥100 时不带小数 | `bridge.ts`(`humanSize`) |
| P0 | **系统通知**：收到文字消息弹 Windows toast（点开回到应用），进程设置 AUMID | `api.rs`(`notify`)、`winshell::set_app_id` |
| P0 | **聊天记录落盘**：`messages.json` 600ms 合并写、每设备留最近 400 条；重启后记录还在，中断的传输统一标成「上次传输被中断」 | `state.rs`(`schedule_save`/`load_history`) |
| P1 | **信任设备**：会话头星标一键收藏，收藏设备自动接收、侧栏带「信任」徽标 | `cmd_toggle_favorite`、`Sidebar.tsx` |
| P1 | **6 位连接码**：本机码显示在设置与二维码弹窗，可一键换一个 | `cmd_connect_code`、`cmd_regenerate_code` |
| P1 | **断点续传**：接收端 `.part` + `.part.meta` sidecar，报价时返回 `offsets`，上传按 `Range` 追加，成功后清 sidecar | `api.rs`、`client.rs` |
| P1 | **传输历史**：从消息里派生全部/接收/发送，可打开文件或定位目录 | `Modals.tsx`(`HistoryModal`) |
| P1 | **可达性诊断**：地址格式 → 网段 → TCP 端口 → 对端身份四步，附中文结论 | `cmd_diagnose`、`ConnectModal` |
| P1 | **置顶 / 开机自启**：整行开关，自启写 `HKCU\…\Run\LinSend`，置顶启动时按设置恢复 | `cmd_set_always_on_top`、`cmd_set_autostart` |
| — | **扫描设备面板**：网段前缀 + 端口（默认 53317），扫描中显示进度与在线设备，可停止/重扫 | `cmd_scan`、`ScanModal` |
| — | **修 bug**：点开设置时顶部标题栏掉成非激活样式（浮层打开后焦点掉出 webview）→ 卡片 `tabIndex=-1` + 打开即 `focus()`，并在浮层出现 60ms 后重刷 DWM 颜色 | `Overlay.tsx`、`App.tsx` |
| — | **手动连接**：端口独立输入框，默认 53317，只允许数字；IP 框可整段粘 `linsend://connect?...` | `ConnectModal` |

### v1.4.3 补丁：兼容对端「加密传输」（HTTPS 双向 TLS）

现象：手动输入手机 IP（如 `192.168.4.190:53317`）连接失败，报 `error sending request for url (http://…/api/localsend/v2/info)`，但诊断里「端口 53317 · TCP 能连上」是绿的。

根因：LanSend 手机版（基于 LocalSend 1.19）默认开「加密传输」，也就是**双向 TLS**——服务端会下 CertificateRequest，客户端不带证书会被直接拒（TLS alert 116 `certificate required`）。桌面前端只会直连 http（或 https 但不带客户端证书），于是「TCP 通、HTTP 立刻断」。

修法：
1. 出站请求统一带上本机自签证书（`tls::client_identity_pem` 把 `cert.der`/`key.der` 转 PEM，`client::set_identity` 注入 reqwest `Identity`），启动时装载一次；
2. reqwest 换 rustls 后端（`rustls-tls`），保留 `danger_accept_invalid_certs`，自签证书照样放行；
3. 探测失败时的报错改为把 https / http 两次的错误都带出来，诊断面板在握手失败时提示「对端可能开了加密传输」。

验证：用本机证书对手机 `openssl s_client -cert … -key …` 拿到 `HTTP/1.1 200 OK`；新版 `linsend.exe --probe <ip:port> <数据目录>` 对自家 HTTPS 服务返回 `OK proto=https`，结果写 `%TEMP%\linsend-probe.txt`。

### v1.4.1 补丁：三处界面修复

| 问题 | 根因 | 修法 |
| --- | --- | --- |
| 点开设置 / 扫描 / 连接等弹窗后，顶部标题栏仍「露出来」一条亮带 | 遮罩（`.ovl-mask`）只压暗 web 内容区，原生标题栏由 DWM 绘制，不在遮罩里 | `cmd_set_titlebar` 增加 `overlay` 参数，按与 `--scrim` 相同的 alpha 混色压暗标题栏底色与文字色；浮层开合时前端重刷。浅色实测 `146,148,152`、深色 `7,8,12`，与内容区一致 |
| 扫描面板里端口框和「开始扫描」按钮上下错位 | 左框带 `description` 多出一行，`items-end` 下把同一行的控件顶到不同基线，按钮靠 `mb-[18px]` 硬凑 | 去掉 `description` 改为下方独立提示行，三控件同基线，删掉负边距 |
| 发送框里套着一条白框线 | HeroUI `flat` 变体自带底色 + `shadow-hair`（深色下就是 1px 白线）+ 焦点 4px 光晕 | 发送框改自绘 `textarea` + `--field` 底色（浅 `#fff` / 深 `#20232b`），无描边、无光晕，仅聚焦时 1px 强调色环；底栏底色同时调深一档，让输入框靠「一层白」立起来 |

---

## 十一、v1.3 这一轮修了什么（历史）

| 问题 | 修法 | 位置 |
| --- | --- | --- |
| 打开连接 / 二维码 / 接收 / 设置弹窗时整屏闪一帧 | 换掉 HeroUI `Modal`，改静态浮层：无模糊、无入场动画、`contain` 隔离重绘 | `src/components/Overlay.tsx`、`Modals.tsx` |
| 头部「⋯」和输入框回形针的下拉同样闪一下 | 换掉 HeroUI `Dropdown`，改绝对定位静态菜单 + 透明遮罩负责点外部关闭 | `Chat.tsx`、`Overlay.tsx` |
| 设置里「深色模式 / 自动接收」开关点不动（命中区只有 32px，WebView2 下常点空） | 整行做成 `role="switch"` 的原生 button，视觉滑块只负责显示 | `Modals.tsx`、`Overlay.tsx` |
| 剪贴板里是文件但拿不到真实路径（网页里复制的图片）时，粘贴被 `preventDefault` 吞掉、什么都没发生 | 改为提示「先存到本地再发」，不再静默失败 | `Chat.tsx`、`App.tsx`(`onNotify`) |
| 输入框草稿所有会话共用一个 state，切设备会把上一台的字带过去（有发错人的风险） | `drafts: Record<deviceId, string>` 按设备保存 | `Chat.tsx` |
| 设置弹窗内容超出后被卡片裁掉、无法滚动 | `SheetBody` 加 `flex-1 min-h-0 overflow-y-auto`，卡片高度由 `max-height` 兜住 | `Overlay.tsx` |
| 文件气泡固定被撑到 344px 宽、右侧一片空白 | 文件行加 `w-fit` | `Chat.tsx` |
| 「关于」里多网卡地址折行难看 | 主 IP + 「等 N 个网卡」 | `Modals.tsx` |
| 侧栏出现「两个太阳」（`IconSettings` 原来是圆 + 8 根放射线，和 `IconSun` 撞脸） | 重画成齿轮（外圈 + 内圈 + 6 根加粗齿） | `Icons.tsx` |
| `IconPhone` 读起来像电池 | 改成竖长圆角矩形 + 顶部细缝 + 底部实心 home 点 | `Icons.tsx` |
| 字号整体偏小（10–13px 居多） | 全站上调约 1px，最小 11px，正文 13.5 / 行高 1.65 | 各组件 |
| 删掉已下线功能的死代码（剪贴板同步分支、无人引用的 `pasteHint`） | 直接清理，`tsc --noEmit` 零报错 | `Sidebar.tsx`、`Chat.tsx` |

同类软件的功能对比与后续缺口清单见 [`docs/竞品功能对比与缺口清单.md`](docs/竞品功能对比与缺口清单.md)。

### 截图

| 浅色 | 深色 |
| --- | --- |
| ![聊天式收发](docs/screenshots/01-浅色-聊天式收发.png) | ![聊天式收发（深色）](docs/screenshots/05-深色-聊天式收发.png) |
| ![收到文件请求](docs/screenshots/02-浅色-收到文件请求.png) | ![收到文件请求（深色）](docs/screenshots/06-深色-收到文件请求.png) |
| ![二维码连接](docs/screenshots/03-浅色-二维码连接.png) | ![二维码连接（深色）](docs/screenshots/07-深色-二维码连接.png) |
| ![设置](docs/screenshots/04-浅色-设置.png) | ![设置（深色）](docs/screenshots/08-深色-设置.png) |
| ![扫描设备](docs/screenshots/09-浅色-扫描设备.png) | ![扫描设备（深色）](docs/screenshots/10-深色-扫描设备.png) |
| ![手动连接与诊断](docs/screenshots/13-浅色-手动连接与诊断.png) | ![传输历史（深色）](docs/screenshots/12-深色-传输历史.png) |
| — | ![失败重试（深色）](docs/screenshots/14-深色-失败重试.png) |

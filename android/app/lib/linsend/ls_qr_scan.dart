import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:zxing2/qrcode.dart';

/// 扫码识别出的「主机 + 端口」。
class LsScanTarget {
  final String host;
  final int? port;

  const LsScanTarget(this.host, this.port);

  String get display => port == null ? host : '$host:$port';

  @override
  String toString() => display;
}

final _ipv4 = RegExp(r'^((25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(25[0-5]|2[0-4]\d|1?\d?\d)$');
final _hostname = RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?)*$');
final _plainHostPort = RegExp(r'^([^:/\s]+)(?::(\d{1,5}))?$');

/// 从二维码文本里提取连接目标，兼容多种写法：
/// - 本软件的「网页接收 / 网页分享」二维码：`http://192.168.1.5:53317/?pin=123456`
/// - 带协议的自定义地址：`lanshare://192.168.1.5:53317`
/// - 纯地址：`192.168.1.5:53317`、`192.168.1.5`
/// - 中间夹了空格或换行的脏数据
///
/// 解析不出合法主机时返回 null（页面提示「不是 LanShare 的连接二维码」）。
LsScanTarget? parseLsScanTarget(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  // 二维码里偶尔会带换行 / 全角冒号
  s = s.replaceAll(RegExp(r'\s+'), '').replaceAll('：', ':');

  String? host;
  int? port;

  final schemeIdx = s.indexOf('://');
  // LanSend 电脑端的「我的二维码」：linsend://connect?ip=...&port=...
  // 这里的主机是固定动作名 connect，真正地址在查询参数里。
  if (schemeIdx >= 0 && s.substring(0, schemeIdx).toLowerCase() == 'linsend') {
    final uri = Uri.tryParse(s);
    if (uri != null && uri.host.toLowerCase() == 'connect') {
      host = uri.queryParameters['ip']?.trim();
      final rawPort = uri.queryParameters['port']?.trim();
      if (rawPort != null && rawPort.isNotEmpty) {
        port = int.tryParse(rawPort);
        if (port == null) return null;
      }
      if (host == null || host.isEmpty) return null;
      return _validatedScanTarget(host, port);
    }
  }
  if (schemeIdx >= 0) {
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty) return null;
    host = uri.host;
    if (uri.hasPort) port = uri.port;
  } else {
    final m = _plainHostPort.firstMatch(s);
    if (m == null) return null;
    host = m.group(1);
    port = m.group(2) == null ? null : int.tryParse(m.group(2)!);
  }

  return _validatedScanTarget(host, port);
}

LsScanTarget? _validatedScanTarget(String? host, int? port) {
  if (host == null || host.isEmpty) return null;
  final ok = _ipv4.hasMatch(host) || _hostname.hasMatch(host);
  if (!ok) return null;
  if (port != null && (port <= 0 || port > 65535)) return null;
  // 域名里必须带点（或本来就是 IPv4），避免把一串随机文字当主机
  if (!_ipv4.hasMatch(host) && !host.contains('.')) return null;
  return LsScanTarget(host, port);
}

/// 本机接收页展示的二维码内容。只包含当前局域网地址和接收端口，
/// 不携带连接码、PIN 或文件信息；地址变化后重新构建即可。
String buildLsOwnQrPayload(String ip, int port) {
  return Uri(
    scheme: 'linsend',
    host: 'connect',
    queryParameters: {'ip': ip, 'port': '$port'},
  ).toString();
}

/// 用 zxing2（纯 Dart，不含 ML Kit / 原生扫描库）从相机的 Y 平面（亮度通道）里解一张二维码。
///
/// - 只取第一块 Y plane，不碰 U/V，省掉 YUV→RGB 的颜色矩阵；
/// - 先把长边按 [maxSide] 缩下来（默认 640），640×360 一帧解码在手机上约 10–25ms；
/// - 用 HybridBinarizer（适合实拍光照不均），失败再试反色（白底黑码的镜像情况）。
///
/// 扫不到任何码时返回 null。
String? decodeQrFromYPlane(
  Uint8List y,
  int width,
  int height,
  int rowStride, {
  int pixelStride = 1,
  int maxSide = 640,
}) {
  if (width <= 0 || height <= 0 || rowStride < width) return null;

  final longest = width > height ? width : height;
  final scale = longest > maxSide ? maxSide / longest : 1.0;
  final sw = (width * scale).round();
  final sh = (height * scale).round();
  if (sw < 40 || sh < 40) return null;

  final grey = Int8List(sw * sh);
  final stepX = width / sw;
  final stepY = height / sh;

  for (var dy = 0; dy < sh; dy++) {
    final sy = (dy * stepY).floor();
    final rowBase = sy * rowStride;
    final dst = dy * sw;
    if (stepX <= 1.0 && pixelStride == 1) {
      // 不缩小的快路径：整行一次性拷过去
      grey.setRange(dst, dst + sw, y, rowBase);
    } else {
      for (var dx = 0; dx < sw; dx++) {
        grey[dst + dx] = y[rowBase + (dx * stepX).floor() * pixelStride];
      }
    }
  }

  for (final inverted in const [false, true]) {
    try {
      final source = RGBLuminanceSource.crop(grey, sw, sh, 0, 0, sw, sh);
      final luminance = inverted ? InvertedLuminanceSource(source) : source;
      final bitmap = BinaryBitmap(HybridBinarizer(luminance));
      final result = QRCodeReader().decode(bitmap);
      final text = result.text;
      if (text.trim().isNotEmpty) return text;
    } on ReaderException {
      // 这一帧没扫到，交给下一帧
    } catch (_) {
      // 数据异常也不要崩页面
    }
  }
  return null;
}

/// 扫码连接页：全屏相机 + 取景框，扫到合法地址立刻返回 [LsScanTarget]。
class LsQrScanPage extends StatefulWidget {
  const LsQrScanPage({super.key});

  @override
  State<LsQrScanPage> createState() => _LsQrScanPageState();
}

class _LsQrScanPageState extends State<LsQrScanPage> with WidgetsBindingObserver {
  CameraController? _controller;

  bool _starting = true;
  bool _denied = false;
  bool _found = false;
  bool _torch = false;
  bool _streaming = false;
  bool _busy = false;
  String? _hint;
  String? _error;
  DateTime _lastTry = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  Future<void> _boot() async {
    if (!mounted) return;
    final old = _controller;
    _controller = null;
    if (old != null) {
      try {
        await old.dispose();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _starting = true;
      _denied = false;
      _found = false;
      _error = null;
      _streaming = false;
      _hint = null;
    });
    final status = await Permission.camera.request();
    if (!mounted) return;
    if (!status.isGranted) {
      setState(() {
        _starting = false;
        _denied = true;
      });
      return;
    }

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('noCamera', '这台设备没有可用相机');
      }
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      _controller = controller;
      await controller.initialize();
      if (!mounted) {
        if (identical(_controller, controller)) _controller = null;
        await controller.dispose();
        return;
      }
      await controller.setFlashMode(FlashMode.off);
      final streamOk = await _startStream(controller);
      setState(() {
        _starting = false;
        if (streamOk) _error = null;
      });
    } on CameraException catch (e) {
      final controller = _controller;
      _controller = null;
      if (controller != null) {
        try {
          await controller.dispose();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = e.description ?? e.code;
      });
    } catch (e) {
      final controller = _controller;
      _controller = null;
      if (controller != null) {
        try {
          await controller.dispose();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = '$e';
      });
    }
  }

  Future<bool> _startStream(CameraController controller) async {
    if (_streaming) return true;
    try {
      await controller.startImageStream(_onFrame);
      _streaming = true;
      if (mounted && _error != null && identical(_controller, controller)) {
        setState(() => _error = null);
      }
      return true;
    } catch (_) {
      // Showing only a quiet viewfinder here made a dead scanner look healthy.
      // Surface the failure; manual IP/QR-from-gallery alternatives still exist.
      _streaming = false;
      if (mounted && identical(_controller, controller) && !_found) {
        setState(() => _error = '预览流启动失败，无法识别二维码。请返回改用手动连接');
      }
      return false;
    }
  }

  Future<void> _stopStream() async {
    if (!_streaming) return;
    _streaming = false;
    try {
      await _controller?.stopImageStream();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 页面在后台时停相机，回来再开
    if (_denied) return;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _stopStream();
        break;
      case AppLifecycleState.resumed:
        final c = _controller;
        if (c != null && !_starting && !_found) {
          _startStream(c);
        }
        break;
      default:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final c = _controller;
    _controller = null;
    if (c != null) {
      c.stopImageStream().catchError((_) {}).whenComplete(() => c.dispose());
    }
    super.dispose();
  }

  /// 每帧相机的亮度平面进来，节流 ~320ms 解一次，尽量不拖累预览。
  void _onFrame(CameraImage image) {
    if (_found || _busy || _denied) return;
    final now = DateTime.now();
    if (now.difference(_lastTry) < const Duration(milliseconds: 320)) return;
    _lastTry = now;

    if (image.planes.isEmpty) return;
    final plane = image.planes.first;

    _busy = true;
    String? text;
    try {
      text = decodeQrFromYPlane(
        plane.bytes,
        image.width,
        image.height,
        plane.bytesPerRow,
        pixelStride: plane.bytesPerPixel ?? 1,
      );
    } catch (_) {
      text = null;
    } finally {
      _busy = false;
    }

    if (text != null) _handleText(text);
  }

  void _handleText(String raw) {
    if (_found) return;
    final target = parseLsScanTarget(raw);
    if (target == null) {
      if (_hint != '这个二维码里没有可用的设备地址，换对方 App 里的二维码试试') {
        HapticFeedback.selectionClick();
        setState(() => _hint = '这个二维码里没有可用的设备地址，换对方 App 里的二维码试试');
      }
      return;
    }
    _found = true;
    HapticFeedback.mediumImpact();
    _stopStream();
    Navigator.of(context).pop(target);
  }

  Future<void> _toggleTorch() async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => _torch = !_torch);
    } catch (_) {}
  }

  Widget _preview() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    final size = c.value.previewSize;
    // previewSize 是横向的（宽 > 高），竖屏要换过来铺满整块区域
    final w = size?.height ?? 1080;
    final h = size?.width ?? 1920;
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: w,
          height: h,
          child: CameraPreview(c),
        ),
      ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Text(
          '相机打不开：$_error\n可以返回改用手动输入 IP，或用「手动连接」里的粘贴。',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.5),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFF05070C),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (!_denied) _preview(),
          if (!_denied && _error != null) _errorView(),
          if (!_denied && _error == null) _ScanMask(hint: _hint),
          if (_denied) _DeniedView(onRetry: _boot, onSettings: openAppSettings),
          // 顶栏
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: [
                    _RoundBtn(
                      icon: Icons.close_rounded,
                      tooltip: '关闭',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 8),
                    const Text('扫码连接', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    _RoundBtn(
                      icon: _torch ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                      tooltip: '手电筒',
                      onTap: _toggleTorch,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_starting)
            const Center(child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 0, 28, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(ls.isPixel ? 3 : 14),
                      ),
                      child: Text(
              '请对方在电脑端 LanSend 的连接页面显示二维码\n或改为手动输入对方的 IP 与端口',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.5),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _RoundBtn({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: Colors.white, size: 21),
        ),
      ),
    );
  }
}

/// 取景遮罩：四周压暗，中间挖一个 250 的方框 + 四角括号
class _ScanMask extends StatelessWidget {
  final String? hint;

  const _ScanMask({this.hint});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) {
          const side = 250.0;
          final left = (box.maxWidth - side) / 2;
          final top = (box.maxHeight - side) / 2 - 30;
          return Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _MaskPainter(rect: Rect.fromLTWH(left, top, side, side))),
              ),
              if (hint != null)
                Positioned(
                  left: 24,
                  right: 24,
                  top: top + side + 18,
                  child: Text(
                    hint!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFFFC857), fontSize: 12.5, height: 1.4),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MaskPainter extends CustomPainter {
  final Rect rect;

  const _MaskPainter({required this.rect});

  @override
  void paint(Canvas canvas, Size size) {
    final mask = Paint()..color = const Color(0x99000000);
    final hole = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(18)));
    canvas.drawPath(hole, mask);

    final corner = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    const l = 24.0;
    final r = rect;
    // 左上
    canvas.drawPath(Path()..moveTo(r.left, r.top + l)..lineTo(r.left, r.top)..lineTo(r.left + l, r.top), corner);
    // 右上
    canvas.drawPath(Path()..moveTo(r.right - l, r.top)..lineTo(r.right, r.top)..lineTo(r.right, r.top + l), corner);
    // 左下
    canvas.drawPath(Path()..moveTo(r.left, r.bottom - l)..lineTo(r.left, r.bottom)..lineTo(r.left + l, r.bottom), corner);
    // 右下
    canvas.drawPath(Path()..moveTo(r.right, r.bottom)..lineTo(r.right, r.bottom - l)..lineTo(r.right - l, r.bottom), corner);
  }

  @override
  bool shouldRepaint(covariant _MaskPainter oldDelegate) => oldDelegate.rect != rect;
}

class _DeniedView extends StatelessWidget {
  final VoidCallback onRetry;
  final VoidCallback onSettings;

  const _DeniedView({required this.onRetry, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 44),
            const SizedBox(height: 14),
            const Text(
              '需要相机权限才能扫码',
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              '授权后只用于识别二维码里的连接地址，不会保存或上传任何画面。',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.5),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: onSettings,
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38)),
                  child: const Text('去系统设置'),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: onRetry,
                  child: const Text('重新授权'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

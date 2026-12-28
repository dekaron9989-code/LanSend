import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/pages/receive_page.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/session_status.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// 自绘的接收请求卡片：居中卡片 + 半透明遮罩，而不是整页接管，
/// 手机和电脑两边都不会被突然换页打断。
class LsReceivePage extends StatefulWidget {
  final ViewProvider<ReceivePageVm> vm;

  const LsReceivePage(this.vm, {super.key});

  @override
  State<LsReceivePage> createState() => _LsReceivePageState();
}

class _LsReceivePageState extends State<LsReceivePage> with Refena {
  @override
  void dispose() {
    // ViewProvider 是这次路由私有的，页面退栈时一起销毁，否则会一直挂着旧会话
    ref.dispose(widget.vm);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final data = context.ref.watch(widget.vm);
    if (data.status == null && data.message == null) {
      // The session ended (declined, canceled or finished): close this opaque
      // route on the next frame instead of leaving a blank full-screen page.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final nav = Navigator.of(context);
        if (nav.canPop()) nav.pop();
      });
      return const PopScope(canPop: true, child: SizedBox.shrink());
    }
    final sender = data.sender;
    final files = data.files;
    final total = files.fold<int>(0, (sum, f) => sum + f.size);
    final isMessage = files.isEmpty && data.message != null;
    final busy = data.status != null && data.status != SessionStatus.waiting;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) data.onDecline();
      },
      child: Scaffold(
        backgroundColor: Colors.black.withValues(alpha: 0.45),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                  decoration: BoxDecoration(
                    color: ls.surface,
                    borderRadius: BorderRadius.circular(Ls.rXl),
                    border: Border.all(color: ls.line),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 28, offset: const Offset(0, 10))],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          LsAvatar(name: sender.alias, fingerprint: sender.fingerprint, size: 44, online: true),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sender.alias.isEmpty ? '未知设备' : sender.alias,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: ls.text, fontSize: 16, fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _subtitle(sender),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: ls.textDim, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          LsChip(label: isMessage ? '消息' : '${files.length} 个文件', color: ls.accent),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // 文件清单（最多展示 4 个，其余折叠成一行）
                      if (files.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: ls.surfaceAlt,
                            borderRadius: BorderRadius.circular(Ls.rMd),
                            border: Border.all(color: ls.line),
                          ),
                          child: Column(
                            children: [
                              ...files.take(4).map((f) => Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 5),
                                    child: Row(
                                      children: [
                                        Icon(Icons.insert_drive_file_rounded, size: 15, color: ls.accent),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            f.fileName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: ls.text, fontSize: 12.5),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(f.size.asReadableFileSize, style: TextStyle(color: ls.textDim, fontSize: 11)),
                                      ],
                                    ),
                                  )),
                              if (files.length > 4)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text('还有 ${files.length - 4} 个文件…', style: TextStyle(color: ls.textDim, fontSize: 11)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text('共 ${files.length} 个 · ${total.asReadableFileSize}', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                          ],
                        ),
                      ],
                      if (data.message != null && data.message!.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: ls.accentSoft,
                            borderRadius: BorderRadius.circular(Ls.rMd),
                          ),
                          child: Text(
                            data.message!.trim(),
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: ls.text, fontSize: 12.5, height: 1.45),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: LsButton(
                              label: '拒绝',
                              variant: LsButtonVariant.ghost,
                              onPressed: busy ? null : data.onDecline,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: LsButton(
                              label: busy ? '处理中…' : '接受',
                              icon: Icons.download_rounded,
                              loading: busy,
                              onPressed: busy ? null : data.onAccept,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }

  static String _subtitle(Device sender) {
    final model = (sender.deviceModel ?? '').trim();
    final ip = sender.ip ?? '';
    if (model.isEmpty) return ip.isEmpty ? '想给你发东西' : ip;
    return ip.isEmpty ? model : '$model · $ip';
  }
}

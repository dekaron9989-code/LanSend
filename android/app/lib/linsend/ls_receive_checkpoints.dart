import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_isolates/transfer_staging.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Lists and clears unfinished incoming data owned by LanShare's private
/// staging directory. It is deliberately not a generic cache cleaner.
class ReceiveCheckpointsSection extends StatefulWidget {
  const ReceiveCheckpointsSection({super.key});

  @override
  State<ReceiveCheckpointsSection> createState() => _ReceiveCheckpointsSectionState();
}

class _ReceiveCheckpointsSectionState extends State<ReceiveCheckpointsSection> {
  List<TransferStagingEntry> _entries = const [];
  bool _loading = true;
  bool _deleting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<List<String>> _roots() async {
    final destination = context.ref.read(settingsProvider).destination;
    final roots = <String>{
      await getDefaultDestinationDirectory(),
      await getCacheDirectory(),
      if (destination != null && destination.isNotEmpty) destination,
    };
    return roots.toList();
  }

  Set<String> _activePaths() {
    final paths = context.ref.read(serverProvider)?.session?.files.values.map((entry) => entry.path).whereType<String>() ?? const <String>[];
    return paths.toSet();
  }

  Future<void> _refresh() async {
    if (!mounted || _loading == false && _deleting) return;
    if (!_loading) setState(() => _loading = true);
    try {
      final entries = await inspectTransferStaging(roots: await _roots());
      if (mounted) {
        setState(() {
          _entries = entries;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = lsT(context, '暂时无法读取未完成文件', 'Unfinished files could not be read'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmAndDelete(List<TransferStagingEntry> selected) async {
    if (_deleting || selected.isEmpty) return;
    final ls = LsColor.of(context);
    final bytes = selected.fold<int>(0, (sum, entry) => sum + entry.size);
    final count = selected.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: ls.surface,
        title: Text(
          lsT(dialogContext, '删除未完成文件？', 'Delete unfinished files?'),
          style: TextStyle(color: ls.text, fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: Text(
          lsT(
            dialogContext,
            '将删除 $count 个未完成接收数据，释放 ${_checkpointSize(bytes)}。删除后无法恢复，需要发送方重新传完这些文件。',
            'This removes $count unfinished receive data ${count == 1 ? 'entry' : 'entries'} and frees ${_checkpointSize(bytes)}. This cannot be undone; the sender must transfer them again.',
          ),
          style: TextStyle(color: ls.textDim, fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(lsT(dialogContext, '取消', 'Cancel'), style: TextStyle(color: ls.textDim)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              lsT(dialogContext, '删除', 'Delete'),
              style: TextStyle(color: ls.isDark ? const Color(0xFFFF8A80) : const Color(0xFFB3261E), fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      final roots = await _roots();
      final report = await deleteTransferStagingEntries(
        roots: roots,
        keys: selected.map((entry) => entry.key).toSet(),
        activePaths: _activePaths(),
      );
      final remaining = await inspectTransferStaging(roots: roots);
      if (!mounted) return;
      setState(() => _entries = remaining);
      if (report.removedEntries == 0) {
        showLsToast(context, lsT(context, '选中的文件正在接收或已被移走，没有删除任何数据', 'The selected data is active or has already moved; nothing was deleted'));
      } else {
        showLsToast(
          context,
          lsT(
            context,
            '已清除 ${report.removedEntries} 项，释放 ${_checkpointSize(report.freedBytes)}',
            'Removed ${report.removedEntries} entries, freed ${_checkpointSize(report.freedBytes)}',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = lsT(context, '删除没有完成，请刷新后重试', 'Deletion did not finish. Refresh and try again.'));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final busy = _loading || _deleting;
    final danger = ls.isDark ? const Color(0xFFFF8A80) : const Color(0xFFB3261E);
    final retained = _entries.fold<int>(0, (sum, entry) => sum + entry.size);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
      decoration: BoxDecoration(
        color: ls.surface,
        borderRadius: BorderRadius.circular(ls.isPixel ? 4 : 16),
        border: Border.all(color: ls.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: ls.accentSoft, borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.history_toggle_off_rounded, size: 18, color: ls.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lsT(context, '未完成的接收', 'Unfinished receives'),
                      style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      lsT(
                        context,
                        '清理本应用保留的未完成数据；不会自动续传，清理后需重新完整发送。',
                        'Clear unfinished data kept by LanShare. Transfers do not resume automatically; after clearing, send again in full.',
                      ),
                      style: TextStyle(color: ls.textDim, fontSize: 11.2, height: 1.35),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: lsT(context, '刷新', 'Refresh'),
                onPressed: busy ? null : _refresh,
                icon: Icon(Icons.refresh_rounded, size: 19, color: busy ? ls.textDim.withValues(alpha: 0.4) : ls.textDim),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading || _deleting)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: LinearProgressIndicator(minHeight: 2, color: ls.accent, backgroundColor: ls.line),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(_error!, style: TextStyle(color: danger, fontSize: 11.5)),
                  ),
                  TextButton(onPressed: busy ? null : _refresh, child: Text(lsT(context, '重试', 'Retry'))),
                ],
              ),
            )
          else if (!_loading && _entries.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 6),
              child: Text(lsT(context, '没有未完成的接收数据', 'No unfinished receive data'), style: TextStyle(color: ls.textDim, fontSize: 11.5)),
            )
          else if (_entries.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 6, bottom: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      lsT(
                        context,
                        '${_entries.length} 项 · 占用 ${_checkpointSize(retained)}',
                        '${_entries.length} ${_entries.length == 1 ? 'entry' : 'entries'} · ${_checkpointSize(retained)} retained',
                      ),
                      style: TextStyle(color: ls.textDim, fontSize: 11.5),
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => _confirmAndDelete(_entries),
                    style: TextButton.styleFrom(foregroundColor: danger, padding: const EdgeInsets.symmetric(horizontal: 8)),
                    child: Text(lsT(context, '全部清理', 'Clear all'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            for (final entry in _entries)
              Padding(
                padding: const EdgeInsets.only(right: 4, top: 5),
                child: Row(
                  children: [
                    Icon(Icons.insert_drive_file_outlined, size: 17, color: ls.textDim),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.finalName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: ls.text, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${_checkpointSize(entry.size)} · ${_checkpointTime(entry.modifiedAt)}',
                            style: TextStyle(color: ls.textDim, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: lsT(context, '删除这项未完成数据', 'Delete this unfinished data'),
                      onPressed: busy ? null : () => _confirmAndDelete([entry]),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.delete_outline_rounded, size: 19, color: busy ? ls.textDim.withValues(alpha: 0.4) : danger),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

String _checkpointSize(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return '${(bytes / 1073741824).toStringAsFixed(2)} GB';
  if (bytes >= 1024 * 1024) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '$bytes B';
}

String _checkpointTime(int epochMs) {
  final time = DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
}

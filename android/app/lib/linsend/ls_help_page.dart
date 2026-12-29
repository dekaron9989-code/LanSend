import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/app_info.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';

/// LanShare 内置帮助：所有说明、协议、隐私都写在 App 里，
/// 不再跳转任何官网 / 仓库 / 文档站，也不依赖外部网页。
class LsHelpPage extends StatelessWidget {
  const LsHelpPage({super.key});

  static String get appVersion => AppBuildInfo.version;
  static String get appBuild => AppBuildInfo.buildNumber;

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return Scaffold(
      backgroundColor: ls.isFx ? Colors.transparent : ls.bg,
      body: LsBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Ls.pagePad, 8, Ls.pagePad, 4),
                child: Row(
                  children: [
                    LsIconButton(icon: Icons.arrow_back_rounded, semanticLabel: '返回', onPressed: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 6),
                    Text('帮助', style: TextStyle(color: ls.text, fontSize: 18, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 28),
                  children: [
                    const LsSectionHeader(title: '快速上手'),
                    _card(
                      ls,
                      const [
                        ('1 · 让对方也打开 LanShare', '两台设备连同一个 Wi-Fi / 热点，保持 App 在前台。'),
                        ('2 · 等设备出现', '首页“附近设备”里出现对方名字后，点它就能进聊天。'),
                        ('3 · 直接发', '输入框发文字，加号发文件/图片/文件夹；对方点接收即可。'),
                        ('4 · 手动连接 / 扫码连接', '收不到时，把首页“本机地址”（IP:端口）填进“手动连接”；也可以让对方在电脑端 LanSend 打开连接二维码，用“扫码连接”扫一下。'),
                      ],
                    ),
                    const LsSectionHeader(title: '收文件存在哪里'),
                    _card(
                      ls,
                      const [
                        ('默认位置', '系统“下载”目录，完成后可在系统文件管理器里找到。'),
                        ('自定义位置', '设置 → 存储位置 → 选择文件夹，可指定任意目录（含 SD 卡）。'),
                        ('恢复默认', '在同一个位置点“恢复默认”，之后收到的文件回到系统下载目录。'),
                        ('找不到文件？', '会话里点文件会直接打开；若被系统清理过，可按文件名在保存目录里重新找。'),
                      ],
                    ),
                    const LsSectionHeader(title: '主题与动效'),
                    _card(
                      ls,
                      const [
                        ('13 套主题包', '设置 → 主题包：4 套基础配色、4 套特效主题、5 套新风格，点一下立即生效并记住。'),
                        ('主题动效', '可以整体关掉（流动性背景、雷达、纸屑、流光全部静态化），更省电。'),
                        ('跟随系统减动效', '系统开启“移除动画”时，App 会自动停用动效。'),
                        ('后台自动省电', '切到后台会暂停全部动效和底部状态刷新；不在传输时不唤醒界面，待机基本零耗电。'),
                      ],
                    ),
                    const LsSectionHeader(title: '安全与隐私'),
                    _card(
                      ls,
                      const [
                        ('只在局域网走', '文件与消息在两台设备之间点对点传，不经过任何服务器。'),
                        ('没有账号、没有遥测', '不需要登录，不上报设备信息与传输内容。'),
                        ('HTTPS 可开', '设置里打开“加密传输”，双方互换证书并校验指纹。'),
                        ('文件校验', '开启 SHA-256 后，坏文件不会被当成好文件收下。'),
                      ],
                    ),
                    const LsSectionHeader(title: '协议兼容'),
                    _card(
                      ls,
                      const [
                        ('传输协议', '兼容 LocalSend 协议 v2（HTTP/HTTPS + 组播发现），可与同协议的其它客户端互传。'),
                        ('文字消息', '文字按 text/plain 的 txt 文件走标准协议，对方任何兼容客户端都能收到。'),
                        ('为兼容所做的取舍', '端口默认 53317；加密开关、校验开关都按协议字段传递，不做私有扩展。'),
                        ('开源许可', '本项目基于 LocalSend 1.19.1（Apache License 2.0）二次开发，按第 4 条保留原许可与版权声明，许可全文与修改说明随源码一同提供。'),
                      ],
                    ),
                    const LsSectionHeader(title: '常见问题'),
                    _card(
                      ls,
                      const [
                        ('对方一直搜不到', '多为路由器开了 AP 隔离 / 访客网络，或系统拦截了本地网络权限；改用手机热点最稳。'),
                        ('发到一半失败', '锁屏后系统会挂起后台任务，保持屏幕常亮再发一次即可。'),
                        ('想确认哪里不通', '设置 → 连接诊断：逐项真检测网络、服务、端口、发现、权限与存储，并给出一键修复按钮。'),
                        ('提示证书不一致', '对方重装过 App，指纹变了；在连接提示里确认新指纹后继续。'),
                        ('换手机怎么保留会话', '会话记录仅存本机，卸载会清空；重要文件请在系统相册/文件里另存。'),
                      ],
                    ),

                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(LsColor ls, List<(String, String)> rows) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
      child: LsCard(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: Column(
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.$1, style: TextStyle(color: ls.text, fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(row.$2, style: TextStyle(color: ls.textDim, fontSize: 12, height: 1.45)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

}

/// 独立“关于”页：只展示版本、协议与许可，不再保留版本更新记录。
class LsAboutPage extends StatelessWidget {
  const LsAboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return Scaffold(
      backgroundColor: ls.isFx ? Colors.transparent : ls.bg,
      body: LsBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Ls.pagePad, 8, Ls.pagePad, 4),
                child: Row(
                  children: [
                    LsIconButton(icon: Icons.arrow_back_rounded, semanticLabel: '返回', onPressed: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 6),
                    Text('关于', style: TextStyle(color: ls.text, fontSize: 18, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 28),
                  children: [
                    const LsSectionHeader(title: '应用信息'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
                      child: _AboutCard(
                        ls: ls,
                        children: [
                          const _AboutBrand(),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: ls.line),
                          const SizedBox(height: 8),
                          _AboutRow(ls: ls, k: '版本', v: '${LsHelpPage.appVersion}（build ${LsHelpPage.appBuild}）'),
                          _AboutRow(ls: ls, k: '包名', v: 'com.lanshare.app'),
                          _AboutRow(ls: ls, k: '平台', v: 'Android · Flutter'),
                        ],
                      ),
                    ),
                    const LsSectionHeader(title: '协议与许可'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
                      child: _AboutCard(
                        ls: ls,
                        children: [
                          _AboutRow(ls: ls, k: '传输协议', v: '兼容 LocalSend v2，支持 HTTP / HTTPS、局域网发现与断点续传。'),
                          _AboutRow(ls: ls, k: '开源许可', v: '基于 LocalSend 1.19.1（Apache License 2.0）二次开发，保留原许可、版权声明与修改说明。'),
                          _AboutRow(ls: ls, k: '隐私', v: '无账号、无遥测；文件与文字只在局域网设备间点对点传输。'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Center(
                      child: Text('LanShare · 局域网直传', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  final LsColor ls;
  final List<Widget> children;
  const _AboutCard({required this.ls, required this.children});
  @override
  Widget build(BuildContext context) => LsCard(padding: const EdgeInsets.fromLTRB(14, 12, 14, 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children));
}

class _AboutBrand extends StatelessWidget {
  const _AboutBrand();
  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(gradient: ls.grad, borderRadius: BorderRadius.circular(ls.cardRadius * 0.45)),
          child: const Icon(Icons.swap_horiz_rounded, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 11),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('LanShare', style: TextStyle(color: ls.text, fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 1),
            Text('局域网直传 · 聊天式收发', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
          ],
        ),
      ],
    );
  }
}

class _AboutRow extends StatelessWidget {
  final LsColor ls;
  final String k;
  final String v;
  const _AboutRow({required this.ls, required this.k, required this.v});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 66, child: Text(k, style: TextStyle(color: ls.textDim, fontSize: 11.5))),
            Expanded(child: Text(v, style: TextStyle(color: ls.text, fontSize: 11.5, height: 1.4))),
          ],
        ),
      );
}

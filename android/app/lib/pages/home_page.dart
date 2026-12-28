import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/init.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/linsend/chat_home.dart';
import 'package:localsend_app/linsend/chat_store.dart';
import 'package:localsend_app/linsend/ls_bottom_bar.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_receive_tab.dart';
import 'package:localsend_app/linsend/ls_settings_tab.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_shortcuts.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_transfer_center.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:localsend_app/widget/responsive_builder.dart';
import 'package:localsend_app/widget/tv_focus_ring.dart';
import 'package:localsend_app/widget/tv_side_menu_focus.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

enum HomeTab {
  send(Icons.forum_rounded),
  receive(Icons.download_rounded),
  settings(Icons.tune_rounded)
  ;

  const HomeTab(this.icon);

  final IconData icon;

  String get label {
    switch (this) {
      case HomeTab.send:
        return '会话';
      case HomeTab.receive:
        return '接收';
      case HomeTab.settings:
        return '设置';
    }
  }
}

class HomePage extends StatefulWidget {
  final HomeTab initialTab;

  /// It is important for the initializing step
  /// because the first init clears the cache
  final bool appStart;

  const HomePage({
    required this.initialTab,
    required this.appStart,
    super.key,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with Refena, WidgetsBindingObserver {
  bool _dragAndDropIndicator = false;
  double? _bottomBarHeight;
  bool _consumingShortcut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeLaunchShortcut());
    ChatStore.instance.load();

    ensureRef((ref) async {
      ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(widget.initialTab));
      await postInit(context, ref, widget.appStart);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _consumeLaunchShortcut();
  }

  Future<void> _consumeLaunchShortcut() async {
    if (_consumingShortcut || !mounted) return;
    _consumingShortcut = true;
    try {
      final action = await LsShortcuts.takeLaunchAction();
      if (!mounted || action == null) return;
      if (action == 'broadcast') {
        context.push(() => const MultiSendPage());
      } else if (action == 'receive') {
        context.ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(HomeTab.receive));
      }
    } finally {
      _consumingShortcut = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Translations.of(context); // rebuild on locale change
    final vm = context.watch(homePageControllerProvider);
    final ls = LsColor.of(context);

    return DropTarget(
      onDragEntered: (_) {
        setState(() {
          _dragAndDropIndicator = true;
        });
      },
      onDragExited: (_) {
        setState(() {
          _dragAndDropIndicator = false;
        });
      },
      onDragDone: (event) async {
        // the drop may contain a mix of files and directories
        final droppedDirectories = event.files.where((file) => Directory(file.path).existsSync()).toList();
        final droppedFiles = event.files.where((file) => !Directory(file.path).existsSync()).toList();

        for (final directory in droppedDirectories) {
          await ref.redux(selectedSendingFilesProvider).dispatchAsync(AddDirectoryAction(directory.path));
        }

        if (droppedFiles.isNotEmpty) {
          await ref
              .redux(selectedSendingFilesProvider)
              .dispatchAsync(
                AddFilesAction(
                  files: droppedFiles,
                  converter: CrossFileConverters.convertXFile,
                ),
              );
        }
        vm.changeTab(HomeTab.send);
      },
      child: ResponsiveBuilder(
        builder: (sizingInformation) {
          return Scaffold(
            backgroundColor: ls.isFx ? Colors.transparent : ls.bg,
            extendBody: sizingInformation.isMobile,
            body: TvSideMenuFocus(
              selectedIndex: vm.currentTab.index,
              menu: sizingInformation.isMobile
                  ? null
                  : NavigationRail(
                      selectedIndex: vm.currentTab.index,
                      onDestinationSelected: (index) => vm.changeTab(HomeTab.values[index]),
                      extended: sizingInformation.isDesktop,
                      backgroundColor: ls.surface,
                      indicatorColor: ls.accentSoft,
                      leading: sizingInformation.isDesktop
                          ? Column(
                              children: [
                                const SizedBox(height: 20),
                                Text(
                                  'LanShare',
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.bold,
                                    color: ls.text,
                                    letterSpacing: 0.2,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 20),
                              ],
                            )
                          : null,
                      destinations: HomeTab.values.map((tab) {
                        return NavigationRailDestination(
                          // The initial tab, not the current one: the tab is only set after the first frame.
                          icon: _RailIcon(icon: tab.icon, autofocus: tab == widget.initialTab),
                          label: Text(
                            switch (tab) {
                              HomeTab.send => lsT(context, '会话', 'Chats'),
                              HomeTab.receive => lsT(context, '接收', 'Receive'),
                              HomeTab.settings => lsT(context, '设置', 'Settings'),
                            },
                          ),
                        );
                      }).toList(),
                    ),
              page: LsBackdrop(
                child: LsBottomInset(
                  height: _bottomBarHeight,
                  child: SafeArea(
                left: sizingInformation.isMobile,
                bottom: false,
                child: Stack(
                  children: [
                    PageView(
                      controller: vm.controller,
                      physics: const NeverScrollableScrollPhysics(),
                      children: const [
                        LinsendChatHome(),
                        LsReceiveTab(),
                        LsSettingsTab(),
                      ],
                    ),
                    const Positioned.fill(child: PixelConfettiOverlay()),
                    if (_dragAndDropIndicator)
                      Container(
                        width: double.infinity,
                        decoration: BoxDecoration(color: ls.bg),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.file_download, size: 128),
                            const SizedBox(height: 30),
                            Text(t.sendTab.placeItems, style: Theme.of(context).textTheme.titleLarge),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              ),
              ),
            ),
            bottomNavigationBar: sizingInformation.isMobile
                ? AnimatedBuilder(
                    animation: ChatStore.instance,
                    builder: (context, _) => LsBottomBar(
                      index: vm.currentTab.index,
                      unread: ChatStore.instance.unreadCount,
                      onChange: (index) => vm.changeTab(HomeTab.values[index]),
                      onHeightChanged: (height) {
                        if (!mounted) return;
                        if (_bottomBarHeight == null || (_bottomBarHeight! - height).abs() > 0.5) {
                          setState(() => _bottomBarHeight = height);
                        }
                      },
                    ),
                  )
                : null,
          );
        },
      ),
    );
  }
}

/// [NavigationRail] has no focus style, so on TV the icon draws the ring around the indicator it is centered in.
class _RailIcon extends StatefulWidget {
  final IconData icon;

  /// On TV, focuses this item when the page opens with nothing focused, so that the first key press starts from the menu.
  /// Otherwise the first Down goes to the topmost control, such as the History button of the Receive tab.
  final bool autofocus;

  const _RailIcon({required this.icon, required this.autofocus});

  @override
  State<_RailIcon> createState() => _RailIconState();
}

class _RailIconState extends State<_RailIcon> {
  bool _didAutofocus = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.autofocus && !_didAutofocus && context.ref.read(tvProvider)) {
      _didAutofocus = true;
      // The destination's ink well owns the focus node; like Focus.autofocus, this only applies if nothing else has focus.
      FocusScope.of(context).autofocus(Focus.of(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // The size of the Material 3 rail indicator, which is laid out the same size around the icon anyway.
      width: 56,
      height: 32,
      child: TvFocusRing(
        shape: const StadiumBorder(),
        child: Center(child: Icon(widget.icon)),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:localsend_app/config/init.dart';
import 'package:localsend_app/config/init_error.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_skin_provider.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/dynamic_colors.dart';
import 'package:localsend_app/widget/tv_text_field_shortcuts.dart';
import 'package:localsend_app/widget/watcher/life_cycle_watcher.dart';
import 'package:localsend_app/widget/watcher/shortcut_watcher.dart';
import 'package:localsend_app/widget/watcher/tray_watcher.dart';
import 'package:localsend_app/widget/watcher/window_brightness_watcher.dart';
import 'package:localsend_app/widget/watcher/window_watcher.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:refena_flutter/addons.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:system_date_time_format/system_date_time_format.dart';

Future<void> main(List<String> args) async {
  final RefenaContainer container;
  try {
    container = await preInit(args);
  } catch (e, stackTrace) {
    showInitErrorApp(
      error: e,
      stackTrace: stackTrace,
    );
    return;
  }

  runApp(
    RefenaScope.withContainer(
      container: container,
      child: SDTFScope(
        child: TranslationProvider(
          child: const LocalSendApp(),
        ),
      ),
    ),
  );
}

class LocalSendApp extends StatelessWidget {
  const LocalSendApp();

  @override
  Widget build(BuildContext context) {
    final ref = context.ref;
    final (themeMode, colorMode, customColor) = ref.watch(
      settingsProvider.select((settings) => (settings.theme, settings.colorMode, settings.customColor)),
    );
    final dynamicColors = ref.watch(dynamicColorsProvider);
    final isTv = ref.watch(tvProvider);
    final skin = ref.watch(lsSkinProvider);
    final fxMotion = ref.watch(lsFxProvider);
    // 特效主题自带固定明暗（极光/像素/全息浅色，霓虹深色），老主题继续跟随系统
    final fixed = skin.fixedBrightness;
    final lightTheme = _withSkin(getTheme(colorMode, customColor, fixed ?? Brightness.light, dynamicColors, isTv: isTv), LsColor.paletteOf(skin, Brightness.light), fixed ?? Brightness.light);
    final darkTheme = _withSkin(getTheme(colorMode, customColor, Brightness.dark, dynamicColors, isTv: isTv), LsColor.paletteOf(skin, Brightness.dark), Brightness.dark);
    final effectiveThemeMode = fixed == Brightness.dark
        ? ThemeMode.dark
        : fixed == Brightness.light
            ? ThemeMode.light
            : colorMode == ColorMode.oled
                ? ThemeMode.dark
                : themeMode;
    return TrayWatcher(
      child: WindowWatcher(
        child: LifeCycleWatcher(
          onChangedState: (AppLifecycleState state) {
            switch (state) {
              case AppLifecycleState.resumed:
                ref.redux(localIpProvider).dispatch(InitLocalIpAction());
                if (checkPlatform([TargetPlatform.iOS, TargetPlatform.android])) {
                  // The OS may have invalidated the sockets of the suspended app without any error ever reaching the accept loop.
                  // ignore: discarded_futures
                  ref.notifier(serverProvider).ensureRunning();
                }
                if (checkPlatform([TargetPlatform.iOS])) {
                  // The multicast sockets die the same silent way but cannot be probed, so always rebind them.
                  ref.redux(parentIsolateProvider).dispatch(IsolateDiscoveryRestartAction());
                }
                break;
              case AppLifecycleState.detached:
                // The main isolate is only exited when all child isolates are exited.
                // https://github.com/localsend/localsend/issues/1568
                ref.redux(parentIsolateProvider).dispatch(IsolateDisposeAction());
                break;
              default:
                break;
            }
          },
          child: ShortcutWatcher(
            child: MaterialApp(
              title: t.appName,
              locale: TranslationProvider.of(context).flutterLocale,
              supportedLocales: AppLocaleUtils.supportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              debugShowCheckedModeBanner: false,
              theme: lightTheme,
              darkTheme: darkTheme,
              themeMode: effectiveThemeMode,
              builder: (context, child) {
                // 系统开了「移除动画」时，不管设置里开没开都按静态渲染
                final systemStill = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
                return LsMotion(
                  enabled: fxMotion && !systemStill,
                  child: WindowBrightnessWatcher(child: TvTextFieldShortcuts(child: child!)),
                );
              },
              navigatorKey: context.read(navigationProvider).key,
              home: RouterinoHome(
                builder: () => const HomePage(
                  initialTab: HomeTab.send,
                  appStart: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 把当前主题包挂到 ThemeData 的扩展上，`LsColor.of(context)` 直接读它，
  /// 这样换配色不需要每个页面改颜色。
  /// 像素电报额外把全局正文字体换成 Zpix（中英全像素）。
  static ThemeData _withSkin(ThemeData base, LsColor color, Brightness effective) {
    var result = base.copyWith(extensions: [LsTheme(color: color)]);
    if (color.isPixel) {
      result = result.copyWith(
        textTheme: result.textTheme.apply(fontFamily: kLsPixelFont, fontFamilyFallback: const [kLsPixelLatin]),
        primaryTextTheme: result.primaryTextTheme.apply(fontFamily: kLsPixelFont, fontFamilyFallback: const [kLsPixelLatin]),
      );
    }
    return result;
  }
}

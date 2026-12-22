import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/store.dart';
import 'floating_nav.dart';
import 'pages/dashboard_page.dart';
import 'pages/networks_page.dart';
import 'pages/nodes_page.dart';
import 'pages/settings_page.dart';
import 'pages/tools_page.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  final store = TpStore();
  runApp(TpApp(store: store));
  unawaited(store.init());
}

class TpApp extends StatelessWidget {
  const TpApp({super.key, required this.store});

  final TpStore store;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final seed = kAccentPalette[store.accentIndex.clamp(0, kAccentPalette.length - 1)];
        return AppScope(
          store: store,
          child: MaterialApp(
            title: 'TierPulse',
            debugShowCheckedModeBanner: false,
            themeMode: store.themeMode,
            themeAnimationDuration: store.animations ? const Duration(milliseconds: 320) : Duration.zero,
            themeAnimationCurve: Curves.easeOutCubic,
            theme: buildPmTheme(brightness: Brightness.light, seed: seed, pureBlack: store.pureBlack),
            darkTheme: buildPmTheme(brightness: Brightness.dark, seed: seed, pureBlack: store.pureBlack),
            home: store.ready ? HomeShell(store: store) : SplashPage(store: store),
          ),
        );
      },
    );
  }
}

class AppScope extends InheritedNotifier<TpStore> {
  const AppScope({super.key, required TpStore store, required super.child}) : super(notifier: store);

  static TpStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 未找到');
    return scope!.notifier!;
  }
}

class HomeNavScope extends InheritedWidget {
  const HomeNavScope({super.key, required this.go, required this.back, required super.child});

  final ValueChanged<int> go;
  final VoidCallback back;

  static HomeNavScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<HomeNavScope>();

  static void jump(BuildContext context, int page) => maybeOf(context)?.go(page);

  /// 从设置等临时页面返回进入前的标签页。
  static void jumpToLastTab(BuildContext context) => maybeOf(context)?.back();

  @override
  bool updateShouldNotify(HomeNavScope oldWidget) => false;
}

class SplashPage extends StatefulWidget {
  const SplashPage({super.key, required this.store});
  final TpStore store;

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF071026) : const Color(0xFFF2F3F5);
    final fg = isDark ? Colors.white : const Color(0xFF111827);
    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.15),
                  radius: 0.85,
                  colors: [const Color(0xFF22D3EE).withValues(alpha: isDark ? 0.16 : 0.12), bg],
                ),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final t = Curves.easeInOut.transform(_controller.value);
                  return Transform.scale(scale: 0.97 + 0.03 * t, child: child);
                },
                child: Image.asset('assets/brand_logo.png', width: 156, height: 156),
              ),
              const SizedBox(height: 10),
              Text('TierPulse', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: fg)),
              const SizedBox(height: 6),
              Text(
                widget.store.initError ?? 'EasyTier 点对点组网',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.6)),
              ),
              const SizedBox(height: 26),
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.6, color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF007AFF)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.store});

  final TpStore store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  int _lastTab = 0;
  late final PageController _controller = PageController();

  static const _navItems = [
    (item: NavDockItem(icon: Icons.grid_view_rounded, label: '仪表盘'), page: 0),
    (item: NavDockItem(icon: Icons.hub_rounded, label: '网络'), page: 1),
    (item: NavDockItem(icon: Icons.share_location_rounded, label: '节点'), page: 2),
    (item: NavDockItem(icon: Icons.handyman_rounded, label: '工具'), page: 3),
    (item: NavDockItem(icon: Icons.settings_rounded, label: '设置'), page: 4),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      widget.store.save();
    }
  }

  void _go(int index) {
    if (index < 0 || index > 4) return;
    if (index == _index) return;
    HapticFeedback.selectionClick();
    if (index != 4) _lastTab = index;
    setState(() => _index = index);
    if (widget.store.animations) {
      _controller.animateToPage(index, duration: const Duration(milliseconds: 340), curve: Curves.easeOutCubic);
    } else {
      _controller.jumpToPage(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final isDark = context.isDark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      ),
      child: HomeNavScope(
        go: _go,
        back: () => _go(_lastTab),
        child: PopScope(
          // 在设置页时拦截系统返回键 / 侧滑返回，回到进入设置前的标签页而不是退出 App。
          canPop: _index != 4,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _index == 4) _go(_lastTab);
          },
          child: Scaffold(
            backgroundColor: pm.page,
            body: PageView(
              controller: _controller,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (i) => setState(() => _index = i),
              children: const [
                DashboardPage(),
                NetworksPage(),
                NodesPage(),
                ToolsPage(),
                SettingsPage(),
              ],
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(21, 0, 21, 8),
              child: FloatingNavDock(
                items: [for (final tab in _navItems) tab.item],
                selectedIndex: _navItems.indexWhere((tab) => tab.page == _index),
                onSelected: (i) => _go(_navItems[i].page),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
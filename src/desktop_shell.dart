part of '../main.dart';

// -----------------------------------------------------------------------------
// desktop/desktop_shell.dart — واجهة الكمبيوتر
// على الشاشات العريضة (ويندوز) يعمل التطبيق بملء النافذة مع شريط جانبي فيه الأقسام:
// الشركات، الملاحظات، الإعدادات.
// على الهاتف تبقى الواجهة المعتادة بالشريط السفلي كما هي.
// -----------------------------------------------------------------------------

/// العرض الذي تبدأ عنده واجهة الكمبيوتر.
const double kDesktopBreakpoint = 900;

/// يختار واجهة الكمبيوتر أو واجهة الهاتف حسب عرض النافذة.
class AppRoot extends StatelessWidget {
  const AppRoot({super.key});

  @override
  Widget build(BuildContext context) {
    final bool desktop = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
    return desktop ? const DesktopShell() : const MobileShell();
  }
}

enum DeskSection { companies, notes, drive, settings }

class _SectionInfo {
  const _SectionInfo(this.label, this.icon, this.selectedIcon, this.color);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Color color;
}

const Map<DeskSection, _SectionInfo> _sectionInfo = <DeskSection, _SectionInfo>{
  DeskSection.companies: _SectionInfo(
    'الشركات',
    Icons.business_center_outlined,
    Icons.business_center_rounded,
    Color(0xFF0F9D58),
  ),
  DeskSection.notes: _SectionInfo('الملاحظات', Icons.lightbulb_outline_rounded, Icons.lightbulb_rounded, Color(0xFFF4B400)),
  DeskSection.drive: _SectionInfo('بيانات', Icons.folder_open_rounded, Icons.folder_rounded, Color(0xFF4285F4)),
  DeskSection.settings: _SectionInfo('الإعدادات', Icons.settings_outlined, Icons.settings_rounded, Color(0xFF667085)),
};

class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> with WidgetsBindingObserver {
  DeskSection _section = DeskSection.companies;
  bool _collapsed = false;
  final Map<DeskSection, GlobalKey<NavigatorState>> _navigators = <DeskSection, GlobalKey<NavigatorState>>{
    for (final DeskSection s in DeskSection.values) s: GlobalKey<NavigatorState>(),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) WalletScope.read(context).refreshRecurring();
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) context.workspace.flush();
  }

  void _select(DeskSection section) {
    if (section == _section) {
      // الضغط على القسم المفتوح يعيده لصفحته الأولى.
      _navigators[section]?.currentState?.popUntil((Route<dynamic> r) => r.isFirst);
      return;
    }
    setState(() => _section = section);
  }

  Widget _page(DeskSection section) => switch (section) {
        DeskSection.companies => const CompaniesPage(),
        DeskSection.notes => const NotesPage(),
        DeskSection.drive => const DrivePage(),
        DeskSection.settings => const _DesktopSettings(),
      };

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        for (int i = 0; i < DeskSection.values.length; i++)
          SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), control: true): () =>
              _select(DeskSection.values[i]),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: Row(
            children: <Widget>[
              _Sidebar(
                selected: _section,
                collapsed: _collapsed,
                onSelect: _select,
                onToggle: () => setState(() => _collapsed = !_collapsed),
              ),
              VerticalDivider(width: 1, thickness: 1, color: palette.divider),
              Expanded(
                child: IndexedStack(
                  index: _section.index,
                  children: <Widget>[
                    for (final DeskSection s in DeskSection.values)
                      SectionBackdrop(
                        slot: s.name,
                        child: HeroControllerScope.none(
                        child: Navigator(
                          key: _navigators[s],
                          onGenerateRoute: (RouteSettings settings) => MaterialPageRoute<void>(
                            settings: settings,
                            builder: (BuildContext context) => Material(
                              type: MaterialType.transparency,
                              child: _page(s),
                            ),
                          ),
                        ),
                        ),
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

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.selected,
    required this.collapsed,
    required this.onSelect,
    required this.onToggle,
  });

  final DeskSection selected;
  final bool collapsed;
  final ValueChanged<DeskSection> onSelect;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Workspace ws = context.workspace;
    final bool dark = context.isDark;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      width: collapsed ? 78 : 258,
      color: palette.card,
      child: SectionBackdrop(
        slot: AppBackgrounds.sidebar,
        baseColor: palette.card,
        child: StoreBuilder(
        stores: <Listenable>[ws.notes, ws.companies, ws.drive, appLock, appBackgrounds],
        builder: (BuildContext context) {
          String? badge(DeskSection s) {
            final int n = switch (s) {
              DeskSection.notes => ws.notes.activeCount,
              DeskSection.drive => ws.drive.items.where((DriveItem i) => !i.folder).length,
              DeskSection.companies => ws.companies.companies.length,
              _ => 0,
            };
            return n == 0 ? null : Fmt.number(n.toDouble());
          }

          Widget item(DeskSection s, int shortcut) => _SidebarItem(
                info: _sectionInfo[s]!,
                selected: selected == s,
                collapsed: collapsed,
                badge: badge(s),
                shortcut: shortcut > 0 ? 'Ctrl+$shortcut' : null,
                onTap: () => onSelect(s),
              );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(
                height: 76,
                child: Row(
                  mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
                  children: <Widget>[
                    if (!collapsed) const SizedBox(width: 18),
                    const AppLogo(size: 40),
                    if (!collapsed) ...<Widget>[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('Private',
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: palette.textPrimary)),
                            Text('شركاتك وملاحظاتك في مكان واحد',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: palette.textMuted)),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              item(DeskSection.companies, 1),
              item(DeskSection.notes, 2),
              item(DeskSection.drive, 3),
              const Spacer(),
              Divider(height: 1, color: palette.divider, indent: 14, endIndent: 14),
              const SizedBox(height: 8),
              item(DeskSection.settings, 4),
              if (appLock.enabled)
                _SidebarItem(
                  info: _SectionInfo('قفل الآن', Icons.lock_outline_rounded, Icons.lock_rounded, palette.textMuted),
                  selected: false,
                  collapsed: collapsed,
                  shortcut: 'Ctrl+L',
                  onTap: appLock.lockNow,
                ),
              if (collapsed) ...<Widget>[
                _SidebarItem(
                  info: _SectionInfo(
                    isEnglish ? 'العربية' : 'English',
                    Icons.translate_rounded,
                    Icons.translate_rounded,
                    palette.textMuted,
                  ),
                  selected: false,
                  collapsed: true,
                  onTap: () => appLanguage.setEnglish(!isEnglish),
                ),
                _SidebarItem(
                  info: _SectionInfo(
                    dark ? 'فاتح' : 'داكن',
                    dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                    dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                    palette.textMuted,
                  ),
                  selected: false,
                  collapsed: true,
                  onTap: () => context.walletRead.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Tooltip(
                        message: 'اللغة',
                        waitDuration: const Duration(milliseconds: 600),
                        child: DualToggle(
                          first: 'عربي',
                          second: 'English',
                          firstIcon: Icons.translate_rounded,
                          secondIcon: Icons.language_rounded,
                          secondSelected: isEnglish,
                          translate: false,
                          onChanged: appLanguage.setEnglish,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Tooltip(
                        message: 'المظهر',
                        waitDuration: const Duration(milliseconds: 600),
                        child: DualToggle(
                          first: 'فاتح',
                          second: 'داكن',
                          firstIcon: Icons.light_mode_outlined,
                          secondIcon: Icons.dark_mode_outlined,
                          secondSelected: dark,
                          onChanged: (bool toDark) =>
                              context.walletRead.setThemeMode(toDark ? ThemeMode.dark : ThemeMode.light),
                        ),
                      ),
                    ],
                  ),
                ),
              _SidebarItem(
                info: _SectionInfo('خلفية هذا القسم', Icons.wallpaper_rounded, Icons.wallpaper_rounded, palette.textMuted),
                selected: false,
                collapsed: collapsed,
                onTap: () => showBackgroundEditor(context, selected.name),
              ),
              _SidebarItem(
                info: _SectionInfo(
                  collapsed ? 'توسيع الشريط' : 'طيّ الشريط',
                  collapsed ? Icons.keyboard_double_arrow_left_rounded : Icons.keyboard_double_arrow_right_rounded,
                  Icons.menu_open_rounded,
                  palette.textMuted,
                ),
                selected: false,
                collapsed: collapsed,
                onTap: onToggle,
              ),
              const SizedBox(height: 12),
            ],
          );
        },
      ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.info,
    required this.selected,
    required this.collapsed,
    required this.onTap,
    this.badge,
    this.shortcut,
  });

  final _SectionInfo info;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;
  final String? badge;
  final String? shortcut;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color accent = context.brand;
    final Color fg = selected ? accent : palette.textSecondary;
    final Widget icon = Icon(selected ? info.selectedIcon : info.icon, color: selected ? accent : info.color, size: 23);

    final Widget content = collapsed
        ? Center(
            child: Badge(
              isLabelVisible: badge != null,
              label: Text(badge ?? ''),
              child: icon,
            ),
          )
        : Row(
            children: <Widget>[
              const SizedBox(width: 14),
              icon,
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  info.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: fg),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: selected ? fade(accent, 0.15) : palette.chip,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(badge!,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: selected ? accent : palette.textMuted)),
                ),
              const SizedBox(width: 12),
            ],
          );

    final String tip = shortcut == null ? info.label : '${info.label}  ($shortcut)';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Tooltip(
        message: collapsed ? tip : (shortcut ?? ''),
        waitDuration: const Duration(milliseconds: 600),
        child: Material(
          color: selected ? fade(accent, context.isDark ? 0.2 : 0.1) : Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(height: 48, child: content),
          ),
        ),
      ),
    );
  }
}

/// يحصر صفحة مصممة للهاتف في عرض مريح وسط مساحة الكمبيوتر.
class _Centered extends StatelessWidget {
  const _Centered({required this.maxWidth, required this.child});

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
    );
  }
}

class _DesktopSettings extends StatelessWidget {
  const _DesktopSettings();

  @override
  Widget build(BuildContext context) => const _Centered(maxWidth: 860, child: SettingsScreen());
}

// -----------------------------------------------------------------------------
// الأقسام الجديدة على الهاتف: تُفتح من صفحة «المزيد».
// -----------------------------------------------------------------------------

class MobileSectionPage extends StatelessWidget {
  const MobileSectionPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(toolbarHeight: 44, scrolledUnderElevation: 0),
      body: SafeArea(top: false, child: child),
    );
  }
}

// -----------------------------------------------------------------------------
// شعار البرنامج: علامة برج الجوزاء ♊ بالذهبي على أزرق لازوردي
// -----------------------------------------------------------------------------

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[AppColors.lapisLight, AppColors.lapisDeep],
        ),
        border: Border.all(color: fade(AppColors.gold, 0.8), width: size >= 60 ? 2 : 1.5),
      ),
      child: CustomPaint(painter: const GeminiPainter(color: AppColors.gold)),
    );
  }
}

/// يرسم علامة الجوزاء: قوس علوي وقوس سفلي يصل بينهما عمودان.
class GeminiPainter extends CustomPainter {
  const GeminiPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width, h = size.height;
    final Paint p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w * 0.075;
    final Path top = Path()
      ..moveTo(w * 0.24, h * 0.24)
      ..quadraticBezierTo(w * 0.5, h * 0.40, w * 0.76, h * 0.24);
    final Path bottom = Path()
      ..moveTo(w * 0.24, h * 0.76)
      ..quadraticBezierTo(w * 0.5, h * 0.60, w * 0.76, h * 0.76);
    canvas
      ..drawPath(top, p)
      ..drawPath(bottom, p)
      ..drawLine(Offset(w * 0.39, h * 0.315), Offset(w * 0.39, h * 0.685), p)
      ..drawLine(Offset(w * 0.61, h * 0.315), Offset(w * 0.61, h * 0.685), p);
  }

  @override
  bool shouldRepaint(GeminiPainter oldDelegate) => oldDelegate.color != color;
}

// -----------------------------------------------------------------------------
// واجهة الهاتف: نفس أقسام الكمبيوتر (الشركات، الملاحظات، الإعدادات) بشريط سفلي
// -----------------------------------------------------------------------------

class MobileShell extends StatefulWidget {
  const MobileShell({super.key});

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> with WidgetsBindingObserver {
  int _index = 0;
  final Map<DeskSection, GlobalKey<NavigatorState>> _navigators = <DeskSection, GlobalKey<NavigatorState>>{
    for (final DeskSection s in DeskSection.values) s: GlobalKey<NavigatorState>(),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) context.workspace.flush();
  }

  Widget _page(DeskSection section) => switch (section) {
        DeskSection.companies => const CompaniesPage(),
        DeskSection.notes => const NotesPage(),
        DeskSection.drive => const DrivePage(),
        DeskSection.settings => const SettingsScreen(),
      };

  void _select(int i) {
    if (i == _index) {
      _navigators[DeskSection.values[i]]?.currentState?.popUntil((Route<dynamic> r) => r.isFirst);
      return;
    }
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final NavigatorState? current = _navigators[DeskSection.values[_index]]?.currentState;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop) return;
        if (current != null && current.canPop()) {
          current.pop();
        } else if (_index != 0) {
          setState(() => _index = 0);
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: <Widget>[
            for (final DeskSection s in DeskSection.values)
              SectionBackdrop(
                slot: s.name,
                child: HeroControllerScope.none(
                  child: Navigator(
                    key: _navigators[s],
                    onGenerateRoute: (RouteSettings settings) => MaterialPageRoute<void>(
                      settings: settings,
                      builder: (BuildContext context) => Material(
                        type: MaterialType.transparency,
                        child: SafeArea(bottom: false, child: _page(s)),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: <NavigationDestination>[
            for (final DeskSection s in DeskSection.values)
              NavigationDestination(
                icon: Icon(_sectionInfo[s]!.icon),
                selectedIcon: Icon(_sectionInfo[s]!.selectedIcon),
                label: tr(_sectionInfo[s]!.label),
              ),
          ],
        ),
      ),
    );
  }
}

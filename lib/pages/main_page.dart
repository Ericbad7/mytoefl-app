import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:toefl/core/resources/auto_test_harvester.dart';
import 'package:toefl/pages/coach_tab_page.dart';
import 'package:toefl/pages/solo_profile_page.dart';
import 'package:toefl/pages/today_dashboard_page.dart';
import 'package:toefl/pages/training_hub_page.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  int _index = 0;
  final ValueNotifier<int> _tabRefreshSignal = ValueNotifier<int>(0);
  late final List<Widget> _pages;

  static const _navItems = [
    (LucideIcons.calendarDays, 'Programme'),
    (LucideIcons.graduationCap, 'Entraînement'),
    (LucideIcons.sparkles, 'Coach IA'),
    (LucideIcons.userRound, 'Profil'),
  ];

  @override
  void initState() {
    super.initState();
    _pages = <Widget>[
      TodayDashboardPage(
        onSwitchTab: _switchTab,
        refreshSignal: _tabRefreshSignal,
      ),
      TrainingHubPage(
        onSwitchTab: _switchTab,
        refreshSignal: _tabRefreshSignal,
      ),
      CoachTabPage(refreshSignal: _tabRefreshSignal),
      SoloProfilePage(refreshSignal: _tabRefreshSignal),
    ];
    _runBackgroundAutoHarvest();
  }

  @override
  void dispose() {
    _tabRefreshSignal.dispose();
    super.dispose();
  }

  Future<void> _runBackgroundAutoHarvest() async {
    final report =
        await AutoTestHarvesterService.instance.maybeRunScheduledHarvest();
    if (!mounted || report == null || !report.ok || report.itemsAdded <= 0) {
      return;
    }
    _tabRefreshSignal.value++;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('🌐 ${report.message}'),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _switchTab(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    _tabRefreshSignal.value++;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final darkBlue = HexColor(mariner900);

    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index != 0) {
          setState(() => _index = 0);
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: _pages,
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFE3EBF6)),
              boxShadow: [
                BoxShadow(
                  color: darkBlue.withValues(alpha: 0.08),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: List.generate(_navItems.length, (i) {
                final (icon, label) = _navItems[i];
                final active = _index == i;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _switchTab(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? primary.withValues(alpha: 0.11)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 21,
                            color: active ? primary : HexColor(neutral60),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight:
                                  active ? FontWeight.w800 : FontWeight.w600,
                              color: active ? primary : HexColor(neutral60),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

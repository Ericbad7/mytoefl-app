import 'package:flutter/material.dart';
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
        behavior: SnackBarBehavior.floating,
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
    final primary = HexColor(mariner800);

    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index != 0) {
          setState(() => _index = 0);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: IndexedStack(
          index: _index,
          children: _pages,
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: HexColor(neutral40).withValues(alpha: 0.45))),
          ),
          child: NavigationBar(
            height: 66,
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            indicatorColor: HexColor(mariner100),
            selectedIndex: _index,
            onDestinationSelected: _switchTab,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              NavigationDestination(
                icon: Icon(Icons.today_outlined, color: HexColor(neutral60)),
                selectedIcon: Icon(Icons.today_rounded, color: primary),
                label: 'Programme',
              ),
              NavigationDestination(
                icon: Icon(Icons.school_outlined, color: HexColor(neutral60)),
                selectedIcon: Icon(Icons.school_rounded, color: primary),
                label: 'Entraînement',
              ),
              NavigationDestination(
                icon: Icon(Icons.auto_awesome_outlined, color: HexColor(neutral60)),
                selectedIcon: Icon(Icons.auto_awesome_rounded, color: primary),
                label: 'Coach IA',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded, color: HexColor(neutral60)),
                selectedIcon: Icon(Icons.person_rounded, color: primary),
                label: 'Profil',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

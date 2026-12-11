import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/navigation_provider.dart';
import '../../theme/app_theme.dart';
import 'views/home_view.dart';
import 'views/dashboard_view.dart';
import '../students/views/student_directory_view.dart';
import 'views/profile_view.dart';
import 'widgets/ble_provisioning_wizard.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  final List<Widget> _views = const [
    HomeView(),
    DashboardView(),
    StudentDirectoryView(),
    ProfileView(),
  ];

  void _openBleProvisioningWizard(BuildContext context) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const BleProvisioningWizard(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentIndex = ref.watch(homeTabNavigationProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: IndexedStack(
        index: currentIndex,
        children: _views,
      ),
      floatingActionButton: currentIndex == 0
          ? FloatingActionButton.extended(
        backgroundColor: AppTheme.primaryPurple,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        icon: const Icon(
          Icons.bluetooth_searching_rounded,
          color: Colors.white,
          size: 20,
        ),
        label: const Text(
          'Pair Device',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.8,
            fontSize: 13,
          ),
        ),
        onPressed: () => _openBleProvisioningWizard(context),
      )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (index) {
          ref.read(homeTabNavigationProvider.notifier).setTab(index);
        },
        backgroundColor: isDark ? AppTheme.darkCardBg : Colors.white,
        indicatorColor: AppTheme.primaryPurple.withAlpha(40),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: AppTheme.primaryPurple),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics_rounded, color: AppTheme.primaryPurple),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.school_outlined),
            selectedIcon: Icon(Icons.school_rounded, color: AppTheme.primaryPurple),
            label: 'Students',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded, color: AppTheme.primaryPurple),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
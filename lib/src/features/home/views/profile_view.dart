import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../theme/app_theme.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/theme_provider.dart';
import '../../../providers/firestore_provider.dart';
import '../../../providers/devices_provider.dart';
import '../widgets/csv_export_dialog.dart';
import '../widgets/ble_provisioning_wizard.dart';
import '../widgets/manage_viewers_sheet.dart';
import '../widgets/terminal_wifi_reconfig_sheet.dart';

class ProfileView extends ConsumerWidget {
  const ProfileView({super.key});

  void _showCustomBatchDialog(BuildContext context, WidgetRef ref, int currentLimit) {
    final controller = TextEditingController(text: currentLimit.toString());
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: isDark ? AppTheme.darkCardBg : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
            width: 2,
          ),
        ),
        title: const Text(
          'CUSTOM BATCH LIMIT',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Specify how many logs to fetch per cycle (Minimum: 100):',
              style: TextStyle(
                color: Theme.of(context).colorScheme.secondary,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
              decoration: InputDecoration(
                hintText: 'e.g. 150',
                filled: true,
                fillColor: isDark ? const Color(0xFF1E1442) : const Color(0xFFEDEBF8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'CANCEL',
              style: TextStyle(
                color: Theme.of(context).colorScheme.secondary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              final parsed = int.tryParse(controller.text.trim());
              if (parsed != null && parsed >= 100) {
                HapticFeedback.selectionClick();
                ref.read(fetchLimitProvider.notifier).setLimit(parsed);
                Navigator.pop(context);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryPurple,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text(
              'APPLY',
              style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  void _handleManageViewers(BuildContext context, WidgetRef ref) {
    HapticFeedback.selectionClick();
    final devices = ref.read(devicesStreamProvider).value ?? [];
    final currentDevice = ref.read(currentDeviceProvider);
    final authUser = ref.read(authStateChangesProvider).value;

    if (devices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No terminals paired to this account.'),
          backgroundColor: AppTheme.colorExit,
        ),
      );
      return;
    }

    final ownedDevices = devices.where((d) => d.ownerUid == authUser?.uid).toList();

    if (ownedDevices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You are a viewer on paired terminals. Only owners can manage viewers.'),
          backgroundColor: AppTheme.colorDenied,
        ),
      );
      return;
    }

    if (ownedDevices.length == 1) {
      showModalBottomSheet(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ManageViewersSheet(device: ownedDevices.first),
      );
      return;
    }

    if (currentDevice != null && currentDevice.ownerUid == authUser?.uid) {
      showModalBottomSheet(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ManageViewersSheet(device: currentDevice),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkCardBg : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(
              color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Select Terminal to Manage Viewers',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 12),
              ...ownedDevices.map((dev) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.terminal_rounded, color: AppTheme.primaryPurple),
                  title: Text(
                    dev.name,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  subtitle: Text(
                    dev.deviceId,
                    style: TextStyle(
                      color: Theme.of(sheetCtx).colorScheme.secondary,
                      fontSize: 12,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    showModalBottomSheet(
                      context: context,
                      useRootNavigator: true,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => ManageViewersSheet(device: dev),
                    );
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Dynamic operator profile subscription
    final operatorAsync = ref.watch(currentOperatorProfileProvider);
    final authUser = ref.watch(authStateChangesProvider).value;

    final displayName = (operatorAsync.value?.displayName != null &&
        operatorAsync.value!.displayName.trim().isNotEmpty)
        ? operatorAsync.value!.displayName.trim()
        : (authUser?.displayName ?? 'Operator');

    final email = (operatorAsync.value?.email != null &&
        operatorAsync.value!.email.trim().isNotEmpty)
        ? operatorAsync.value!.email.trim()
        : (authUser?.email ?? 'no-email@domain.com');

    final themeMode = ref.watch(themeProvider);
    final currentFetchLimit = ref.watch(fetchLimitProvider);
    final isDark = themeMode == ThemeMode.dark;

    final isPreset = [100, 250, 500, 1000].contains(currentFetchLimit);
    final cardBg = isDark ? AppTheme.darkCardBg : Colors.white;
    final cardBorder = isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder;

    return Scaffold(
      appBar: AppBar(
        title: const Text('PROFILE'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // User Card
              Container(
                padding: const EdgeInsets.all(18.0),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: cardBorder, width: 2),
                  boxShadow: const [
                    BoxShadow(color: Color(0x14000000), offset: Offset(0, 4)),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [Color(0xFF8B5CF6), Color(0xFF3B82F6)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        border: Border.all(color: Colors.white, width: 2.5),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        displayName.isNotEmpty ? displayName[0].toUpperCase() : 'O',
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            email,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.secondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // SYSTEM SETTINGS SECTION
              const Padding(
                padding: EdgeInsets.only(left: 4.0, bottom: 8.0),
                child: Text(
                  'SYSTEM SETTINGS',
                  style: TextStyle(
                    color: Color(0xFF9CA3AF),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.0,
                  ),
                ),
              ),

              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: cardBorder, width: 2),
                  boxShadow: const [
                    BoxShadow(color: Color(0x14000000), offset: Offset(0, 4)),
                  ],
                ),
                child: Column(
                  children: [
                    // Dark Mode Toggle with isolated click boundary
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryPurple.withAlpha(50),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.dark_mode_rounded, color: AppTheme.primaryPurple),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Dark Mode',
                                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                                ),
                                Text(
                                  'Tactical dark theme',
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.secondary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: isDark,
                            activeTrackColor: AppTheme.primaryPurple,
                            activeThumbColor: Colors.white,
                            onChanged: (val) {
                              HapticFeedback.lightImpact();
                              ref.read(themeProvider.notifier).toggleTheme();
                            },
                          ),
                        ],
                      ),
                    ),

                    Divider(height: 1, color: cardBorder),

                    // Batch Limit Control
                    ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.colorShield.withAlpha(50),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.sync_alt_rounded, color: AppTheme.colorShield),
                      ),
                      title: const Text('Batch Fetch Size', style: TextStyle(fontWeight: FontWeight.w900)),
                      subtitle: Text(
                        'Pulls $currentFetchLimit logs per batch',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.secondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      trailing: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: isPreset ? currentFetchLimit : -1,
                          dropdownColor: cardBg,
                          borderRadius: BorderRadius.circular(16),
                          items: [
                            const DropdownMenuItem(value: 100, child: Text('100 Logs', style: TextStyle(fontWeight: FontWeight.bold))),
                            const DropdownMenuItem(value: 250, child: Text('250 Logs', style: TextStyle(fontWeight: FontWeight.bold))),
                            const DropdownMenuItem(value: 500, child: Text('500 Logs', style: TextStyle(fontWeight: FontWeight.bold))),
                            const DropdownMenuItem(value: 1000, child: Text('1000 Logs', style: TextStyle(fontWeight: FontWeight.bold))),
                            DropdownMenuItem(
                              value: -1,
                              child: Text(
                                !isPreset ? 'Custom ($currentFetchLimit)' : 'Custom...',
                                style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryPurple),
                              ),
                            ),
                          ],
                          onChanged: (newVal) {
                            HapticFeedback.selectionClick();
                            if (newVal == -1) {
                              _showCustomBatchDialog(context, ref, currentFetchLimit);
                            } else if (newVal != null) {
                              ref.read(fetchLimitProvider.notifier).setLimit(newVal);
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // HARDWARE & TERMINAL ACCESS SECTION
              const Padding(
                padding: EdgeInsets.only(left: 4.0, bottom: 8.0),
                child: Text(
                  'HARDWARE & TERMINAL ACCESS',
                  style: TextStyle(
                    color: Color(0xFF9CA3AF),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.0,
                  ),
                ),
              ),

              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: cardBorder, width: 2),
                  boxShadow: const [
                    BoxShadow(color: Color(0x14000000), offset: Offset(0, 4)),
                  ],
                ),
                child: Column(
                  children: [
                    // BLE Pairing Wizard Tile
                    ListTile(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        BleProvisioningWizard.show(context);
                      },
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryPurple.withAlpha(35),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.bluetooth_searching_rounded, color: AppTheme.primaryPurple),
                      ),
                      title: const Text(
                        'Pair New Terminal',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                      subtitle: Text(
                        'Provision ESP32 node via BLE & claim ownership',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.secondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFF9CA3AF)),
                    ),

                    Divider(height: 1, color: cardBorder),

                    // Terminal Access Delegation Tile
                    ListTile(
                      onTap: () => _handleManageViewers(context, ref),
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.colorShield.withAlpha(35),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.group_add_outlined, color: AppTheme.colorShield),
                      ),
                      title: const Text(
                        'Manage Terminal Viewers',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                      subtitle: Text(
                        'Delegate read-only monitoring rights via @gmail.com',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.secondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFF9CA3AF)),
                    ),
                    Divider(height: 1, color: cardBorder),

// Terminal Wi-Fi Re-Configuration Tile
                    ListTile(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        final currentDevice = ref.read(currentDeviceProvider);
                        if (currentDevice == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('No terminal currently selected.'),
                              backgroundColor: AppTheme.colorExit,
                            ),
                          );
                          return;
                        }
                        TerminalWifiReconfigSheet.show(context, currentDevice);
                      },
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryPurple.withAlpha(35),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.wifi_protected_setup_rounded, color: AppTheme.primaryPurple),
                      ),
                      title: const Text(
                        'Update Terminal Wi-Fi',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                      subtitle: Text(
                        'Update network credentials via local BLE setup mode',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.secondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFF9CA3AF)),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // DATA & AUDIT MANAGEMENT SECTION
              const Padding(
                padding: EdgeInsets.only(left: 4.0, bottom: 8.0),
                child: Text(
                  'DATA & AUDIT MANAGEMENT',
                  style: TextStyle(
                    color: Color(0xFF9CA3AF),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.0,
                  ),
                ),
              ),

              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: cardBorder, width: 2),
                  boxShadow: const [
                    BoxShadow(color: Color(0x14000000), offset: Offset(0, 4)),
                  ],
                ),
                child: ListTile(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    CsvExportDialog.show(context);
                  },
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.colorEntry.withAlpha(45),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.file_download_outlined, color: AppTheme.colorEntry),
                  ),
                  title: const Text(
                    'Generate Audit Report',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                  subtitle: Text(
                    'Export CSV with attendance and durations',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.secondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFF9CA3AF)),
                ),
              ),

              const SizedBox(height: 28),

              // Logout Button
              ElevatedButton.icon(
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  ref.read(authControllerProvider.notifier).logout();
                },
                icon: const Icon(Icons.logout_rounded, color: Colors.white),
                label: const Text(
                  'LOG OUT',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.0,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.colorDenied,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  elevation: 0,
                  shadowColor: Colors.transparent,
                ),
              ),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }
}
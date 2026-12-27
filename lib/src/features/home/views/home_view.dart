import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../models/access_log.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/devices_provider.dart';
import '../../../providers/firestore_provider.dart';
import '../../../providers/navigation_provider.dart';
import '../../../theme/app_theme.dart';
import '../widgets/csv_export_dialog.dart';
import '../widgets/manage_viewers_sheet.dart';
import '../widgets/student_scan_detail_sheet.dart';
import '../widgets/terminal_wifi_reconfig_sheet.dart';

class HomeView extends ConsumerStatefulWidget {
  const HomeView({super.key});

  @override
  ConsumerState<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<HomeView> {
  String _formatPingTime(DateTime timestamp) {
    if (timestamp.millisecondsSinceEpoch == 0) return 'Never connected';

    final diff = DateTime.now().difference(timestamp);
    if (diff.isNegative || diff.inMinutes < 2) return 'Active just now';

    final minutes = diff.inMinutes;
    final hours = diff.inHours;
    final totalDays = diff.inDays;

    if (totalDays > 0) {
      int remainingDays = totalDays;
      final years = remainingDays ~/ 365;
      remainingDays %= 365;
      final months = remainingDays ~/ 30;
      final days = remainingDays % 30;

      final parts = <String>[];
      if (years > 0) parts.add('${years}y');
      if (months > 0) parts.add('${months}m');
      if (days > 0) parts.add('${days}d');

      if (parts.isEmpty) return 'Offline today';
      return 'Offline for ${parts.join(' ')}';
    }

    if (hours > 0) return 'Online ${hours}h ago';
    return 'Online ${minutes}m ago';
  }

  // String _formatRelativeTime(DateTime timestamp) => _formatPingTime(timestamp);

  void _safeShowRenameDialog(BuildContext context, DeviceModel device) {
    final textController = TextEditingController(text: device.name);
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogCtx) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        return AlertDialog(
          backgroundColor: isDark ? AppTheme.darkCardBg : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: isDark
                  ? AppTheme.darkCardBorder
                  : AppTheme.lightCardBorder,
              width: 1.5,
            ),
          ),
          title: Text(
            'Rename Terminal',
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black87,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: textController,
              autofocus: true,
              style: TextStyle(color: isDark ? Colors.white : Colors.black87),
              decoration: InputDecoration(
                labelText: 'Terminal Name',
                labelStyle: const TextStyle(color: AppTheme.primaryPurple),
                filled: true,
                fillColor: isDark
                    ? theme.scaffoldBackgroundColor
                    : Colors.grey.shade100,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Name cannot be empty'
                  : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                final nav = Navigator.of(dialogCtx, rootNavigator: true);
                if (nav.canPop()) nav.pop();
              },
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryPurple,
              ),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final newName = textController.text.trim();
                await ref
                    .read(devicesNotifierProvider.notifier)
                    .renameDevice(device.deviceId, newName);

                if (!dialogCtx.mounted) return;
                final nav = Navigator.of(dialogCtx, rootNavigator: true);
                if (nav.canPop()) nav.pop();
              },
              child: const Text('Save', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _safeShowDeleteDialog(BuildContext context, DeviceModel device) {
    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogCtx) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        return AlertDialog(
          backgroundColor: isDark ? AppTheme.darkCardBg : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppTheme.colorDenied, width: 1.5),
          ),
          title: Text(
            'Delete Terminal',
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black87,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            device.name.trim().toUpperCase() ==
                    device.deviceId.trim().toUpperCase()
                ? 'Are you sure you want to remove "${device.deviceId}"? This action cannot be undone.'
                : 'Are you sure you want to remove "${device.name}" (${device.deviceId})? This action cannot be undone.',
            style: TextStyle(
              color: isDark ? Colors.white70 : Colors.black87,
              fontSize: 13,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                final nav = Navigator.of(dialogCtx, rootNavigator: true);
                if (nav.canPop()) nav.pop();
              },
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.colorDenied,
              ),
              onPressed: () async {
                await ref
                    .read(devicesNotifierProvider.notifier)
                    .deleteDevice(device.deviceId);

                if (!dialogCtx.mounted) return;
                final nav = Navigator.of(dialogCtx, rootNavigator: true);
                if (nav.canPop()) nav.pop();
              },
              child: const Text(
                'Delete',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  void _safeOpenManageViewers(BuildContext context, DeviceModel device) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ManageViewersSheet(device: device),
    );
  }

  void _safeOpenCsvExport(BuildContext context) {
    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (_) => const CsvExportDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final operatorProfile = ref.watch(currentOperatorProfileProvider).value;
    final authUser = ref.watch(authStateChangesProvider).value;
    final logs = ref.watch(accessLogsProvider);
    final currentDevice = ref.watch(currentDeviceProvider);

    final displayName =
        (operatorProfile?.displayName != null &&
            operatorProfile!.displayName.trim().isNotEmpty)
        ? operatorProfile.displayName.trim()
        : (authUser?.displayName?.isNotEmpty == true
              ? authUser!.displayName!.trim()
              : 'Terminal Operator');

    final bool isOwner =
        currentDevice != null &&
        authUser != null &&
        currentDevice.ownerUid == authUser.uid;

    final latestScanTime = logs.isNotEmpty ? logs.first.timestamp : null;
    final DateTime? effectivePing = currentDevice != null
        ? (currentDevice.lastPing.millisecondsSinceEpoch > 0
              ? (latestScanTime != null &&
                        latestScanTime.isAfter(currentDevice.lastPing)
                    ? latestScanTime
                    : currentDevice.lastPing)
              : latestScanTime)
        : null;

    final bool isTerminalActive =
        currentDevice != null &&
        currentDevice.isOnline &&
        effectivePing != null &&
        !DateTime.now().difference(effectivePing).isNegative &&
        DateTime.now().difference(effectivePing).inMinutes < 10;

    final recentLogs = logs.take(10).toList();

    final cardBg = isDark ? AppTheme.darkCardBg : Colors.white;
    final cardBorder = isDark
        ? AppTheme.darkCardBorder
        : AppTheme.lightCardBorder;
    final mutedTextColor = isDark ? Colors.white60 : Colors.black54;

    final terminalTitle = currentDevice?.name ?? 'Main Gate Terminal';
    final hasCustomName =
        currentDevice != null &&
        currentDevice.name.trim().toUpperCase() !=
            currentDevice.deviceId.trim().toUpperCase();

    final terminalSubtitle = currentDevice != null
        ? (effectivePing != null
              ? '${_formatPingTime(effectivePing)}${hasCustomName ? ' • ${currentDevice.deviceId}' : ''}'
              : 'Never connected • ${currentDevice.firmwareVersion}${hasCustomName ? ' • ${currentDevice.deviceId}' : ''}')
        : 'Awaiting device association';

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppTheme.primaryPurple,
          onRefresh: () async {
            ref.invalidate(devicesStreamProvider);
            ref.invalidate(accessLogsProvider);
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Tactical Navigation Bar
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'AEGISIQ TERMINAL',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4,
                            color: mutedTextColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          displayName,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.file_download_outlined,
                        color: AppTheme.primaryPurple,
                      ),
                      tooltip: 'Export CSV Audit',
                      onPressed: () => _safeOpenCsvExport(context),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // 1. Terminal Fleet / Status Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: isTerminalActive
                          ? AppTheme.colorEntry.withAlpha(120)
                          : cardBorder,
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: isTerminalActive
                                      ? AppTheme.colorEntry
                                      : AppTheme.colorExit,
                                  shape: BoxShape.circle,
                                  boxShadow: isTerminalActive
                                      ? [
                                          BoxShadow(
                                            color: AppTheme.colorEntry
                                                .withAlpha(160),
                                            blurRadius: 8,
                                            spreadRadius: 2,
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isTerminalActive
                                    ? 'TERMINAL ACTIVE'
                                    : 'TERMINAL IDLE',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.1,
                                  color: isTerminalActive
                                      ? AppTheme.colorEntry
                                      : AppTheme.colorExit,
                                ),
                              ),
                            ],
                          ),
                          if (currentDevice != null && isOwner)
                            PopupMenuButton<String>(
                              icon: Icon(
                                Icons.more_vert,
                                size: 20,
                                color: isDark ? Colors.white70 : Colors.black54,
                              ),
                              color: cardBg,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(color: cardBorder),
                              ),
                              onSelected: (choice) {
                                if (choice == 'rename') {
                                  _safeShowRenameDialog(context, currentDevice);
                                } else if (choice == 'wifi') {
                                  TerminalWifiReconfigSheet.show(
                                    context,
                                    currentDevice,
                                  );
                                } else if (choice == 'viewers') {
                                  _safeOpenManageViewers(
                                    context,
                                    currentDevice,
                                  );
                                } else if (choice == 'delete') {
                                  _safeShowDeleteDialog(context, currentDevice);
                                }
                              },
                              itemBuilder: (ctx) => [
                                PopupMenuItem(
                                  value: 'rename',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                        color: isDark
                                            ? Colors.white70
                                            : Colors.black54,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Rename',
                                        style: TextStyle(
                                          color: isDark
                                              ? Colors.white
                                              : Colors.black87,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'wifi',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.wifi_protected_setup_rounded,
                                        size: 18,
                                        color: AppTheme.primaryPurple,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Update Wi-Fi',
                                        style: TextStyle(
                                          color: isDark
                                              ? Colors.white
                                              : Colors.black87,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'viewers',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.people_outline,
                                        size: 18,
                                        color: isDark
                                            ? Colors.white70
                                            : Colors.black54,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Manage Viewers',
                                        style: TextStyle(
                                          color: isDark
                                              ? Colors.white
                                              : Colors.black87,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                        color: AppTheme.colorDenied,
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        'Delete Terminal',
                                        style: TextStyle(
                                          color: AppTheme.colorDenied,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  terminalTitle,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  terminalSubtitle,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: mutedTextColor,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryPurple.withAlpha(35),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isOwner ? 'OWNER' : 'VIEWER',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.8,
                                color: AppTheme.primaryPurple,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 2. Campus Traffic Analytics Container
                _buildAnalyticsCard(
                  logs,
                  isDark,
                  cardBg,
                  cardBorder,
                  mutedTextColor,
                ),

                const SizedBox(height: 20),

                // 3. Live Access Stream Header with "View All" Redirection to Dashboard
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'LIVE TELEMETRY STREAM',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                        color: mutedTextColor,
                      ),
                    ),
                    Row(
                      children: [
                        Text(
                          'Showing ${recentLogs.length} Latest',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryPurple,
                          ),
                        ),
                        if (logs.length > 10) ...[
                          const SizedBox(width: 6),
                          Text(
                            '•',
                            style: TextStyle(
                              fontSize: 11,
                              color: mutedTextColor,
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () {
                              ref
                                  .read(homeTabNavigationProvider.notifier)
                                  .setTab(1);
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Text(
                                'View All',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  color: AppTheme.primaryPurple,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Scans Feed List (Strictly capped to recentLogs)
                if (recentLogs.isEmpty)
                  Container(
                    height: 130,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: cardBorder),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'No telemetry logs captured for this terminal.',
                      style: TextStyle(color: mutedTextColor, fontSize: 13),
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: recentLogs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = recentLogs[index];
                      final isDenied = item.action == 'DENIED';
                      final isEntry = item.action == 'ENTRY';

                      final badgeColor = isDenied
                          ? AppTheme.colorDenied
                          : (isEntry
                                ? AppTheme.colorEntry
                                : AppTheme.colorExit);

                      final IconData actionIcon = isDenied
                          ? Icons.gpp_bad_rounded
                          : (isEntry
                                ? Icons.login_rounded
                                : Icons.logout_rounded);

                      final formattedDate = DateFormat(
                        'd MMM • HH:mm:ss',
                      ).format(item.timestamp);

                      return InkWell(
                        onTap: () => StudentScanDetailSheet.show(context, item),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isDenied
                                  ? AppTheme.colorDenied.withAlpha(120)
                                  : cardBorder,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: badgeColor.withAlpha(25),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  actionIcon,
                                  color: badgeColor,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: isDark
                                            ? Colors.white
                                            : Colors.black87,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${item.enrollment} • Sem ${item.sem}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: mutedTextColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: badgeColor,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      item.action,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    formattedDate,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: mutedTextColor,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnalyticsCard(
    List<AccessLog> logs,
    bool isDark,
    Color cardBg,
    Color cardBorder,
    Color mutedTextColor,
  ) {
    int entriesCount = 0;
    int exitsCount = 0;
    int deniedCount = 0;
    final List<int> hourlyBins = List<int>.filled(24, 0);

    for (final log in logs) {
      final act = log.action.toUpperCase();
      if (act == 'ENTRY') {
        entriesCount++;
      } else if (act == 'EXIT') {
        exitsCount++;
      } else if (act == 'DENIED') {
        deniedCount++;
      }
      hourlyBins[log.timestamp.hour]++;
    }

    final total = logs.length;
    final int entryPct = total > 0 ? ((entriesCount / total) * 100).round() : 0;
    final int exitPct = total > 0 ? ((exitsCount / total) * 100).round() : 0;
    final int deniedPct = total > 0 ? ((deniedCount / total) * 100).round() : 0;

    int maxHour = 1;
    for (int i = 0; i < 24; i++) {
      if (hourlyBins[i] > maxHour) maxHour = hourlyBins[i];
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: cardBorder, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'CAMPUS TRAFFIC ANALYTICS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.8,
                  color: mutedTextColor,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.primaryPurple.withAlpha(35),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$total Filtered Scans',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.primaryPurple,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              SizedBox(
                width: 90,
                height: 90,
                child: PieChart(
                  PieChartData(
                    sectionsSpace: 3,
                    centerSpaceRadius: 24,
                    sections: [
                      if (entriesCount > 0)
                        PieChartSectionData(
                          value: entriesCount.toDouble(),
                          color: AppTheme.colorEntry,
                          showTitle: false,
                          radius: 18,
                        ),
                      if (exitsCount > 0)
                        PieChartSectionData(
                          value: exitsCount.toDouble(),
                          color: AppTheme.colorExit,
                          showTitle: false,
                          radius: 18,
                        ),
                      if (deniedCount > 0)
                        PieChartSectionData(
                          value: deniedCount.toDouble(),
                          color: AppTheme.colorDenied,
                          showTitle: false,
                          radius: 18,
                        ),
                      if (total == 0)
                        PieChartSectionData(
                          value: 1,
                          color: cardBorder,
                          showTitle: false,
                          radius: 18,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  children: [
                    _buildLegendItem(
                      'Entries',
                      entriesCount,
                      entryPct,
                      AppTheme.colorEntry,
                      isDark,
                    ),
                    const SizedBox(height: 6),
                    _buildLegendItem(
                      'Exits',
                      exitsCount,
                      exitPct,
                      AppTheme.colorExit,
                      isDark,
                    ),
                    const SizedBox(height: 6),
                    _buildLegendItem(
                      'Denied',
                      deniedCount,
                      deniedPct,
                      AppTheme.colorDenied,
                      isDark,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Divider(height: 1, color: cardBorder),
          const SizedBox(height: 14),
          Text(
            'HOURLY SCAN VOLUME (00:00 - 23:00)',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              color: mutedTextColor,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 95,
            child: BarChart(
              BarChartData(
                maxY: maxHour.toDouble() * 1.15,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 18,
                      getTitlesWidget: (val, meta) {
                        final h = val.toInt();
                        if (h == 6 ||
                            h == 10 ||
                            h == 14 ||
                            h == 18 ||
                            h == 22) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 4.0),
                            child: Text(
                              '${h}h',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: mutedTextColor,
                              ),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                ),
                barGroups: List.generate(24, (index) {
                  final val = hourlyBins[index].toDouble();
                  return BarChartGroupData(
                    x: index,
                    barRods: [
                      BarChartRodData(
                        toY: val,
                        color: val > 0
                            ? AppTheme.primaryPurple
                            : Colors.transparent,
                        width: 7,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3),
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(
    String label,
    int count,
    int pct,
    Color color,
    bool isDark,
  ) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 12,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const Spacer(),
        Text(
          '$count ($pct%)',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 12,
            color: color,
          ),
        ),
      ],
    );
  }
}

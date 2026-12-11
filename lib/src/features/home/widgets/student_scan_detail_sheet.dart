import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../models/access_log.dart';
import '../../../theme/app_theme.dart';
import 'quick_enroll_dialog.dart';

class StudentScanDetailSheet extends ConsumerWidget {
  final AccessLog log;

  const StudentScanDetailSheet({
    super.key,
    required this.log,
  });

  static Future<void> show(BuildContext context, AccessLog log) {
    return showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StudentScanDetailSheet(log: log),
    );
  }

  IconData _getActionIcon(String action) {
    switch (action.toUpperCase()) {
      case 'ENTRY':
        return Icons.login_rounded;
      case 'EXIT':
        return Icons.logout_rounded;
      case 'DENIED':
      default:
        return Icons.gpp_bad_rounded;
    }
  }

  /// Modern floating toast that automatically dismisses after 5 seconds
  /// or can be dismissed manually by the user
  void _showModernToast({
    required BuildContext context,
    required String message,
    required bool isSuccess,
  }) {
    final overlay = Overlay.of(context);
    late OverlayEntry overlayEntry;
    Timer? autoDismissTimer;

    void removeToast() {
      autoDismissTimer?.cancel();
      if (overlayEntry.mounted) {
        overlayEntry.remove();
      }
    }

    autoDismissTimer = Timer(const Duration(seconds: 5), removeToast);

    overlayEntry = OverlayEntry(
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final accentColor = isSuccess ? AppTheme.colorEntry : AppTheme.colorDenied;

        return Positioned(
          top: MediaQuery.of(ctx).padding.top + 16,
          left: 16,
          right: 16,
          child: Material(
            color: Colors.transparent,
            child: TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              tween: Tween(begin: 0.0, end: 1.0),
              builder: (context, val, child) {
                return Transform.scale(
                  scale: 0.85 + (val * 0.15),
                  child: Opacity(
                    opacity: val.clamp(0.0, 1.0),
                    child: child,
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF140D2D) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: accentColor.withAlpha(140),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: accentColor.withAlpha(50),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: accentColor.withAlpha(30),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isSuccess ? Icons.check_circle_rounded : Icons.error_rounded,
                        color: accentColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isSuccess ? 'Enrollment Successful' : 'Enrollment Alert',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            message,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? Colors.white70 : Colors.black54,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: removeToast,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: isDark ? Colors.white54 : Colors.black45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    overlay.insert(overlayEntry);
  }

  void _openQuickEnroll(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (_) => QuickEnrollDialog(log: log),
    );

    if (result == true && context.mounted) {
      final nav = Navigator.of(context, rootNavigator: true);
      if (nav.canPop()) nav.pop();

      _showModernToast(
        context: context,
        message: 'Student enrolled. All logs with this card UID have been updated.',
        isSuccess: true,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final action = log.action.toUpperCase();
    final isDenied = action == 'DENIED';
    final isEntry = action == 'ENTRY';

    final badgeColor = isDenied
        ? AppTheme.colorDenied
        : (isEntry ? AppTheme.colorEntry : AppTheme.colorExit);

    final cardBg = isDark ? AppTheme.darkCardBg : Colors.white;
    final cardBorder = isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder;
    final mutedTextColor = isDark ? Colors.white60 : Colors.black54;

    final formattedTimestamp = DateFormat('yyyy-MM-dd HH:mm:ss').format(log.timestamp);

    return Container(
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: cardBorder, width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: badgeColor.withAlpha(25),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _getActionIcon(action),
                  color: badgeColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      log.name,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'TERMINAL: ${log.gateId.toUpperCase()}',
                      style: TextStyle(
                        fontSize: 11,
                        color: mutedTextColor,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  action,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Divider(height: 1, color: cardBorder),
          const SizedBox(height: 16),
          _buildInfoRow(
            'Card UID / Alias',
            log.uid.isNotEmpty ? log.uid : log.enrollment,
            isDark,
            mutedTextColor,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            'Enrollment ID',
            log.enrollment,
            isDark,
            mutedTextColor,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            'Department',
            log.department,
            isDark,
            mutedTextColor,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            'Semester',
            'Semester ${log.sem}',
            isDark,
            mutedTextColor,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            'Timestamp',
            formattedTimestamp,
            isDark,
            mutedTextColor,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            'Verification Status',
            log.status.isNotEmpty ? log.status : (isDenied ? 'DENIED' : 'VERIFIED'),
            isDark,
            mutedTextColor,
          ),
          if (isDenied) ...[
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryPurple,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded, color: Colors.white, size: 20),
                label: const Text(
                  'QUICK ENROLL CARD TO STUDENT',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                    fontSize: 13,
                  ),
                ),
                onPressed: () => _openQuickEnroll(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, bool isDark, Color mutedTextColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            color: mutedTextColor,
          ),
        ),
        Text(
          value.isNotEmpty ? value : 'N/A',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
      ],
    );
  }
}
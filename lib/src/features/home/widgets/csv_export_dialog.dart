import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../theme/app_theme.dart';
import '../../../providers/firestore_provider.dart';
import '../../../services/csv_export_service.dart';

class CsvExportDialog extends ConsumerStatefulWidget {
  const CsvExportDialog({super.key});

  static void show(BuildContext context) {
    HapticFeedback.selectionClick();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const CsvExportDialog(),
    );
  }

  @override
  ConsumerState<CsvExportDialog> createState() => _CsvExportDialogState();
}

class _CsvExportDialogState extends ConsumerState<CsvExportDialog> {
  late DateTimeRange _selectedRange;
  String _selectedPreset = 'Last 7 Days';

  bool _isProcessing = false;
  int _processedCount = 0;
  int _totalCount = 0;
  String _statusText = 'Preparing records...';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedRange = DateTimeRange(
      start: now.subtract(const Duration(days: 6)),
      end: now,
    );
  }

  void _applyPreset(String preset) {
    if (_isProcessing) return;
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    DateTime start;
    DateTime end = now;

    switch (preset) {
      case 'Today':
        start = now;
        break;
      case 'Last 7 Days':
        start = now.subtract(const Duration(days: 6));
        break;
      case 'This Month':
        start = DateTime(now.year, now.month, 1);
        break;
      default:
        return;
    }

    setState(() {
      _selectedPreset = preset;
      _selectedRange = DateTimeRange(start: start, end: end);
    });
  }

  Future<void> _pickCustomRange() async {
    if (_isProcessing) return;
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _selectedRange,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: AppTheme.primaryPurple,
              onPrimary: Colors.white,
              surface: Theme.of(context).cardTheme.color,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _selectedPreset = 'Custom';
        _selectedRange = picked;
      });
    }
  }

  Future<void> _startExportProcess() async {
    HapticFeedback.mediumImpact();
    setState(() {
      _isProcessing = true;
      _processedCount = 0;
      _totalCount = 0;
      _statusText = 'Querying active logs...';
    });

    final allLogs = ref.read(accessLogsProvider);

    try {
      final file = await CsvExportService.generateAuditCsvFile(
        allLogs: allLogs,
        dateRange: _selectedRange,
        onProgress: (current, total) {
          if (mounted) {
            setState(() {
              _processedCount = current;
              _totalCount = total;
              _statusText = 'Processing: $current / $total students';
            });
          }
        },
      );

      if (!mounted) return;

      if (file == null) {
        setState(() => _isProcessing = false);
        _showErrorSnackbar('No activity logs found in the selected range.');
        return;
      }

      setState(() => _statusText = 'Opening share sheet...');
      await Future.delayed(const Duration(milliseconds: 200));

      if (!mounted) return;
      Navigator.pop(context);

      final box = context.findRenderObject() as RenderBox?;
      final origin = box != null ? box.localToGlobal(Offset.zero) & box.size : null;

      await CsvExportService.shareCsvFile(
        file: file,
        dateRange: _selectedRange,
        sharePositionOrigin: origin,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isProcessing = false);
        _showErrorSnackbar('Export failed: ${e.toString()}');
      }
    }
  }

  void _showErrorSnackbar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppTheme.colorDenied,
        content: Text(
          message,
          style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF140D2D) : Colors.white;
    final cardBorder = isDark ? const Color(0xFF2C1E55) : const Color(0xFFE2DCF3);
    final fieldBg = isDark ? const Color(0xFF1C133D) : const Color(0xFFF4F1FA);

    final dateDisplay = DateFormat('dd MMM yyyy').format(_selectedRange.start) ==
        DateFormat('dd MMM yyyy').format(_selectedRange.end)
        ? DateFormat('dd MMM yyyy').format(_selectedRange.start)
        : '${DateFormat('dd MMM yyyy').format(_selectedRange.start)} - ${DateFormat('dd MMM yyyy').format(_selectedRange.end)}';

    final progressRatio = _totalCount > 0 ? (_processedCount / _totalCount) : 0.0;
    final percentDisplay = (progressRatio * 100).toInt();

    return Dialog(
      backgroundColor: cardBg,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: cardBorder, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Modal Header
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.primaryPurple.withAlpha(45),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.file_download_outlined, color: AppTheme.primaryPurple, size: 24),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'EXPORT AUDIT CSV',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, letterSpacing: 0.3),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Compile campus duration records',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF9CA3AF)),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Uniform Preset Filter Chips
            Row(
              children: ['Today', 'Last 7 Days', 'This Month'].map((preset) {
                final isSelected = _selectedPreset == preset;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3.0),
                    child: InkWell(
                      onTap: () => _applyPreset(preset),
                      borderRadius: BorderRadius.circular(12),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: 38,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppTheme.primaryPurple
                              : (isDark ? const Color(0xFF1E1442) : const Color(0xFFEDEBF8)),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected ? AppTheme.primaryPurple : cardBorder,
                            width: 1.2,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            preset,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isSelected
                                  ? Colors.white
                                  : (isDark ? Colors.white70 : const Color(0xFF4C3B87)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),

            const SizedBox(height: 14),

            // Aligned Date Range Selector Tile
            InkWell(
              onTap: _pickCustomRange,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _selectedPreset == 'Custom' ? AppTheme.primaryPurple : cardBorder,
                    width: 1.5,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_today_rounded, size: 18, color: AppTheme.primaryPurple),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'AUDIT DATE RANGE',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF9CA3AF),
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            dateDisplay,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.edit_calendar_rounded, size: 18, color: Color(0xFF9CA3AF)),
                  ],
                ),
              ),
            ),

            // Deterministic Progress Section
            if (_isProcessing) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cardBorder, width: 1.2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _statusText,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryPurple,
                          ),
                        ),
                        Text(
                          '$percentDisplay%',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.colorEntry,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _totalCount > 0 ? progressRatio : null,
                        minHeight: 6,
                        backgroundColor: cardBorder,
                        color: AppTheme.colorEntry,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),

            // Balanced Action Row
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: _isProcessing ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: cardBorder, width: 1.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(
                        'CANCEL',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.secondary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton(
                      onPressed: _isProcessing ? null : _startExportProcess,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryPurple,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                      child: const Text(
                        'EXPORT & SHARE',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          color: Colors.white,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
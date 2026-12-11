import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../theme/app_theme.dart';
import '../../../providers/firestore_provider.dart';
import '../../../models/access_log.dart';
import '../widgets/student_scan_detail_sheet.dart';

final logSearchQueryProvider = StateProvider.autoDispose<String>((ref) => '');
final logDateRangeProvider = StateProvider.autoDispose<DateTimeRange?>((ref) => null);
final selectedActionFilterProvider = StateProvider.autoDispose<String>((ref) => 'All');
final selectedDeptFilterProvider = StateProvider.autoDispose<String>((ref) => 'All');
final selectedSemFilterProvider = StateProvider.autoDispose<String>((ref) => 'All');

final dynamicDeptOptionsProvider = Provider.autoDispose<List<String>>((ref) {
  final logs = ref.watch(accessLogsProvider);
  final depts = logs
      .map((l) => l.department.trim())
      .where((d) => d.isNotEmpty && d != 'N/A')
      .toSet()
      .toList()
    ..sort();
  return ['All', ...depts];
});

final dynamicSemOptionsProvider = Provider.autoDispose<List<String>>((ref) {
  final logs = ref.watch(accessLogsProvider);
  final sems = logs
      .map((l) => l.sem)
      .where((s) => s > 0)
      .toSet()
      .toList()
    ..sort();
  return ['All', ...sems.map((s) => 'Sem $s')];
});

final filteredLogsProvider = Provider.autoDispose<List<AccessLog>>((ref) {
  final logs = ref.watch(accessLogsProvider);
  final query = ref.watch(logSearchQueryProvider).trim().toLowerCase();
  final dateRange = ref.watch(logDateRangeProvider);
  final selectedAction = ref.watch(selectedActionFilterProvider);
  final selectedDept = ref.watch(selectedDeptFilterProvider);
  final selectedSem = ref.watch(selectedSemFilterProvider);

  return logs.where((log) {
    final matchesSearch = query.isEmpty ||
        log.enrollment.toLowerCase().contains(query) ||
        log.name.toLowerCase().contains(query);

    final matchesAction = selectedAction == 'All' ||
        log.action.toUpperCase() == selectedAction.toUpperCase();

    final matchesDept = selectedDept == 'All' ||
        log.department.toLowerCase().contains(selectedDept.toLowerCase());

    final matchesSem = selectedSem == 'All' ||
        'Sem ${log.sem}'.toLowerCase() == selectedSem.toLowerCase();

    bool matchesDate = true;
    if (dateRange != null) {
      final logDate = log.timestamp;
      final start = DateTime(
        dateRange.start.year,
        dateRange.start.month,
        dateRange.start.day,
      );
      final end = DateTime(
        dateRange.end.year,
        dateRange.end.month,
        dateRange.end.day,
        23, 59, 59, 999,
      );
      matchesDate = !logDate.isBefore(start) && !logDate.isAfter(end);
    }

    return matchesSearch && matchesAction && matchesDept && matchesSem && matchesDate;
  }).toList();
});

class DashboardView extends ConsumerStatefulWidget {
  const DashboardView({super.key});

  @override
  ConsumerState<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends ConsumerState<DashboardView> {
  late final TextEditingController _searchController;
  late final ScrollController _scrollController;
  bool _showBackToTop = false;

  static const List<String> _actionOptions = ['All', 'ENTRY', 'EXIT', 'DENIED'];

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _scrollController = ScrollController();
    _scrollController.addListener(_scrollListener);
  }

  void _scrollListener() {
    final shouldShow = _scrollController.offset >= 1800;
    if (shouldShow != _showBackToTop) {
      setState(() {
        _showBackToTop = shouldShow;
      });
    }
  }

  void _scrollToTop() {
    HapticFeedback.mediumImpact();
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _resetAllFilters() {
    HapticFeedback.mediumImpact();
    _searchController.clear();
    ref.read(logSearchQueryProvider.notifier).state = '';
    ref.read(logDateRangeProvider.notifier).state = null;
    ref.read(selectedActionFilterProvider.notifier).state = 'All';
    ref.read(selectedDeptFilterProvider.notifier).state = 'All';
    ref.read(selectedSemFilterProvider.notifier).state = 'All';
    _scrollToTop();
  }

  Future<void> _selectDateRange() async {
    HapticFeedback.selectionClick();
    final currentRange = ref.read(logDateRangeProvider);
    final now = DateTime.now();

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: DateTime(now.year + 1),
      initialDateRange: currentRange,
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

    if (!mounted) return;

    if (picked != null) {
      HapticFeedback.selectionClick();
      ref.read(logDateRangeProvider.notifier).state = picked;
      _scrollToTop();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(logSearchQueryProvider, (prev, next) {
      if (prev != next && _scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    });

    final rawLogs = ref.watch(accessLogsProvider);
    final logs = ref.watch(filteredLogsProvider);
    final dateRange = ref.watch(logDateRangeProvider);
    final searchQuery = ref.watch(logSearchQueryProvider);
    final selectedAction = ref.watch(selectedActionFilterProvider);
    final selectedDept = ref.watch(selectedDeptFilterProvider);
    final selectedSem = ref.watch(selectedSemFilterProvider);

    final deptOptions = ref.watch(dynamicDeptOptionsProvider);
    final semOptions = ref.watch(dynamicSemOptionsProvider);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasActiveFilter = searchQuery.isNotEmpty ||
        dateRange != null ||
        selectedAction != 'All' ||
        selectedDept != 'All' ||
        selectedSem != 'All';

    if (_searchController.text != searchQuery) {
      _searchController.text = searchQuery;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('ACTIVITY LOGS'),
      ),
      floatingActionButton: AnimatedScale(
        scale: _showBackToTop ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: SizedBox(
          width: 48,
          height: 48,
          child: FloatingActionButton(
            onPressed: _scrollToTop,
            backgroundColor: AppTheme.primaryPurple,
            elevation: 4,
            shape: const CircleBorder(),
            child: const Icon(
              Icons.keyboard_arrow_up_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: CustomScrollView(
          controller: _scrollController,
          physics: const ClampingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 6.0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 46,
                            decoration: BoxDecoration(
                              color: isDark ? AppTheme.darkCardBg : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
                                width: 1.5,
                              ),
                            ),
                            child: TextField(
                              controller: _searchController,
                              onChanged: (val) {
                                ref.read(logSearchQueryProvider.notifier).state = val;
                              },
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Search enrollment or name...',
                                hintStyle: TextStyle(
                                  color: Theme.of(context).colorScheme.secondary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                                prefixIcon: const Icon(
                                  Icons.search_rounded,
                                  color: AppTheme.primaryPurple,
                                  size: 20,
                                ),
                                suffixIcon: _searchController.text.isNotEmpty
                                    ? IconButton(
                                  icon: const Icon(Icons.cancel_rounded, size: 16),
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    _searchController.clear();
                                    ref.read(logSearchQueryProvider.notifier).state = '';
                                  },
                                )
                                    : null,
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: _selectDateRange,
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            height: 46,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: dateRange != null
                                  ? AppTheme.primaryPurple
                                  : (isDark ? AppTheme.darkCardBg : Colors.white),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: dateRange != null
                                    ? AppTheme.primaryPurple
                                    : (isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder),
                                width: 1.5,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.date_range_rounded,
                                  size: 18,
                                  color: dateRange != null
                                      ? Colors.white
                                      : Theme.of(context).colorScheme.secondary,
                                ),
                                if (dateRange != null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    '${DateFormat('dd/MM').format(dateRange.start)}-${DateFormat('dd/MM').format(dateRange.end)}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (hasActiveFilter) ...[
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: _resetAllFilters,
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              height: 46,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: AppTheme.colorDenied.withAlpha(25),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: AppTheme.colorDenied, width: 1.5),
                              ),
                              child: const Icon(
                                Icons.filter_alt_off_rounded,
                                size: 18,
                                color: AppTheme.colorDenied,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (rawLogs.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        height: 38,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.darkCardBg : const Color(0xFFE4E0F5),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          children: _actionOptions.map((opt) {
                            final isSelected = opt == selectedAction;
                            Color activeColor = AppTheme.primaryPurple;
                            if (opt == 'ENTRY') activeColor = AppTheme.colorEntry;
                            if (opt == 'EXIT') activeColor = AppTheme.colorExit;
                            if (opt == 'DENIED') activeColor = AppTheme.colorDenied;

                            return Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  ref.read(selectedActionFilterProvider.notifier).state = opt;
                                  _scrollToTop();
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  decoration: BoxDecoration(
                                    color: isSelected ? activeColor : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Center(
                                    child: Text(
                                      opt,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                        color: isSelected
                                            ? Colors.white
                                            : (isDark ? Colors.white60 : const Color(0xFF4C3B87)),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _buildDropdownSelector(
                              context: context,
                              label: 'Dept',
                              currentValue: deptOptions.contains(selectedDept) ? selectedDept : 'All',
                              options: deptOptions,
                              onChanged: (val) {
                                HapticFeedback.selectionClick();
                                ref.read(selectedDeptFilterProvider.notifier).state = val;
                                _scrollToTop();
                              },
                              isDark: isDark,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildDropdownSelector(
                              context: context,
                              label: 'Sem',
                              currentValue: semOptions.contains(selectedSem) ? selectedSem : 'All',
                              options: semOptions,
                              onChanged: (val) {
                                HapticFeedback.selectionClick();
                                ref.read(selectedSemFilterProvider.notifier).state = val;
                                _scrollToTop();
                              },
                              isDark: isDark,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 4)),
            logs.isEmpty
                ? SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Container(
                  margin: const EdgeInsets.all(24),
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.darkCardBg : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
                      width: 2,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.search_off_rounded, size: 44, color: AppTheme.colorShield),
                      const SizedBox(height: 12),
                      Text(
                        hasActiveFilter
                            ? "No matching logs found"
                            : "No scans registered yet",
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                      ),
                    ],
                  ),
                ),
              ),
            )
                : SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
              sliver: SliverList.builder(
                itemCount: logs.length,
                itemBuilder: (context, index) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => StudentScanDetailSheet.show(context, logs[index]),
                    child: LogItemCard(
                      key: ValueKey(logs[index].logId),
                      log: logs[index],
                      isDark: isDark,
                    ),
                  );
                },
              ),
            ),
            const SliverToBoxAdapter(
              child: SizedBox(height: 30),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDropdownSelector({
    required BuildContext context,
    required String label,
    required String currentValue,
    required List<String> options,
    required ValueChanged<String> onChanged,
    required bool isDark,
  }) {
    final isFiltered = currentValue != 'All';

    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: isFiltered
            ? AppTheme.primaryPurple.withAlpha(35)
            : (isDark ? AppTheme.darkCardBg : Colors.white),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isFiltered
              ? AppTheme.primaryPurple
              : (isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder),
          width: 1.5,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: currentValue,
          isDense: true,
          isExpanded: true,
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: isFiltered ? AppTheme.primaryPurple : Theme.of(context).colorScheme.secondary,
          ),
          dropdownColor: isDark ? AppTheme.darkCardBg : Colors.white,
          borderRadius: BorderRadius.circular(16),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: isFiltered
                ? AppTheme.primaryPurple
                : (isDark ? Colors.white70 : const Color(0xFF1E144F)),
          ),
          items: options.map((opt) {
            return DropdownMenuItem<String>(
              value: opt,
              child: Text(
                opt == 'All' ? '$label: All' : opt,
                overflow: TextOverflow.ellipsis,
              ),
            );
          }).toList(),
          onChanged: (newVal) {
            if (newVal != null) onChanged(newVal);
          },
        ),
      ),
    );
  }
}

class LogItemCard extends StatelessWidget {
  final AccessLog log;
  final bool isDark;

  const LogItemCard({
    super.key,
    required this.log,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final isEntry = log.action == "ENTRY";
    final isDenied = log.action == "DENIED";

    final badgeColor = isDenied
        ? AppTheme.colorDenied
        : (isEntry ? AppTheme.colorEntry : AppTheme.colorExit);

    final badgeIcon = isDenied
        ? Icons.block
        : (isEntry ? Icons.login_rounded : Icons.logout_rounded);

    final timeStr = DateFormat('dd MMM • HH:mm:ss').format(log.timestamp);

    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkCardBg : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
            width: 1.5,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0F000000),
              offset: Offset(0, 3),
              blurRadius: 0,
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            children: [
              Stack(
                alignment: Alignment.bottomRight,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [badgeColor.withAlpha(77), badgeColor],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(Icons.person, color: Colors.white, size: 24),
                  ),
                  Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      color: badgeColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Icon(badgeIcon, size: 8, color: Colors.white),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      log.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 5,
                      runSpacing: 3,
                      children: [
                        _buildPillTag(log.enrollment, isDark),
                        _buildPillTag('SEM ${log.sem}', isDark),
                        _buildPillTag(log.department, isDark),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: badgeColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      log.action,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 9.5,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    timeStr,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.secondary,
                      fontWeight: FontWeight.w800,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPillTag(String text, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF332565) : const Color(0xFFDFDAF4),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          color: isDark ? const Color(0xFFC7BCEB) : const Color(0xFF4C3B87),
        ),
      ),
    );
  }
}
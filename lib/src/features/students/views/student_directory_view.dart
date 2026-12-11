import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../theme/app_theme.dart';
import '../../../providers/student_directory_provider.dart';
import '../../../utils/session_pairing_engine.dart';
import 'student_profile_page.dart';

class StudentDirectoryView extends ConsumerStatefulWidget {
  const StudentDirectoryView({super.key});

  @override
  ConsumerState<StudentDirectoryView> createState() => _StudentDirectoryViewState();
}

class _StudentDirectoryViewState extends ConsumerState<StudentDirectoryView> {
  int? _selectedSemester;
  String? _selectedDepartment;
  late final TextEditingController _searchController;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _resetToSemesters() {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedSemester = null;
      _selectedDepartment = null;
      _searchQuery = '';
      _searchController.clear();
    });
  }

  void _resetToDepartments() {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedDepartment = null;
      _searchQuery = '';
      _searchController.clear();
    });
  }

  bool _handleBack() {
    if (_selectedDepartment != null) {
      _resetToDepartments();
      return false;
    }
    if (_selectedSemester != null) {
      _resetToSemesters();
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final allStudents = ref.watch(allStudentsMetricsProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final onCampusCount = allStudents.where((s) => s.isOnCampusToday).length;

    return PopScope(
      canPop: _selectedSemester == null && _selectedDepartment == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBack();
        }
      },
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          title: const Text('STUDENT DIRECTORY'),
          leading: _selectedSemester != null
              ? IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: _handleBack,
          )
              : null,
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Headcount Summary Metrics Container
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    _buildSummaryCard(
                      title: 'TOTAL STUDENTS',
                      value: '${allStudents.length}',
                      color: AppTheme.colorShield,
                      isDark: isDark,
                    ),
                    const SizedBox(width: 8),
                    _buildSummaryCard(
                      title: 'IN CAMPUS TODAY',
                      value: '$onCampusCount',
                      color: AppTheme.colorEntry,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),

              // Drill-Down Breadcrumbs
              if (_selectedSemester != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF191035) : const Color(0xFFF2EFFB),
                    border: Border(
                      bottom: BorderSide(
                        color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
                        width: 1,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      InkWell(
                        onTap: _resetToSemesters,
                        child: const Text(
                          'Semesters',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryPurple,
                          ),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 16, color: theme.colorScheme.secondary),
                      InkWell(
                        onTap: _selectedDepartment != null ? _resetToDepartments : null,
                        child: Text(
                          'Sem $_selectedSemester',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: _selectedDepartment != null
                                ? AppTheme.primaryPurple
                                : (isDark ? Colors.white : Colors.black),
                          ),
                        ),
                      ),
                      if (_selectedDepartment != null) ...[
                        Icon(Icons.chevron_right_rounded, size: 16, color: theme.colorScheme.secondary),
                        Expanded(
                          child: Text(
                            _selectedDepartment!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: isDark ? Colors.white : Colors.black,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              // Content Area
              Expanded(
                child: allStudents.isEmpty
                    ? _buildEmptyView('No student records indexed yet', isDark, theme)
                    : _buildCurrentLevelView(allStudents, isDark, theme),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentLevelView(List<StudentMetrics> allStudents, bool isDark, ThemeData theme) {
    if (_selectedSemester == null) {
      final availableSems = allStudents
          .map((s) => s.sem)
          .where((s) => s > 0)
          .toSet()
          .toList()
        ..sort();

      return ListView.separated(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: availableSems.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final sem = availableSems[index];
          final studentCount = allStudents.where((s) => s.sem == sem).length;
          final onCampusCount = allStudents.where((s) => s.sem == sem && s.isOnCampusToday).length;

          return _buildNavigationCard(
            title: 'Semester $sem',
            subtitle: '$studentCount Registered Students',
            statusInfo: '$onCampusCount In Campus',
            isDark: isDark,
            theme: theme,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                _selectedSemester = sem;
              });
            },
          );
        },
      );
    }

    if (_selectedDepartment == null) {
      final semStudents = allStudents.where((s) => s.sem == _selectedSemester).toList();
      final availableDepts = semStudents
          .map((s) => s.department.trim())
          .where((d) => d.isNotEmpty && d != 'N/A')
          .toSet()
          .toList()
        ..sort();

      return ListView.separated(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: availableDepts.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final dept = availableDepts[index];
          final count = semStudents.where((s) => s.department == dept).length;
          final onCampusCount = semStudents.where((s) => s.department == dept && s.isOnCampusToday).length;

          return _buildNavigationCard(
            title: dept,
            subtitle: '$count Enrolled in Sem $_selectedSemester',
            statusInfo: '$onCampusCount In Campus',
            isDark: isDark,
            theme: theme,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                _selectedDepartment = dept;
              });
            },
          );
        },
      );
    }

    final filtered = allStudents.where((s) {
      final matchesDeptSem = s.sem == _selectedSemester && s.department == _selectedDepartment;
      final q = _searchQuery.trim().toLowerCase();
      final matchesQuery = q.isEmpty ||
          s.name.toLowerCase().contains(q) ||
          s.enrollment.toLowerCase().contains(q);
      return matchesDeptSem && matchesQuery;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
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
                setState(() {
                  _searchQuery = val;
                });
              },
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Search student name or enrollment...',
                hintStyle: TextStyle(
                  color: theme.colorScheme.secondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
                prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.primaryPurple, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                  icon: const Icon(Icons.cancel_rounded, size: 16),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                    });
                  },
                )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? _buildEmptyView('No students match your search', isDark, theme)
              : ListView.separated(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            itemCount: filtered.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final student = filtered[index];
              return _buildMinimalStudentCard(student, isDark, theme);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMinimalStudentCard(StudentMetrics student, bool isDark, ThemeData theme) {
    final isOnCampus = student.isOnCampusToday;
    final statusColor = isOnCampus ? AppTheme.colorEntry : AppTheme.colorExit;

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => StudentProfilePage(student: student),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkCardBg : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    student.name,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    student.enrollment,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.secondary,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withAlpha(35),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: statusColor, width: 1.2),
              ),
              child: Text(
                isOnCampus ? 'IN CAMPUS' : 'OUT OF CAMPUS',
                style: TextStyle(
                  color: statusColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.arrow_forward_ios_rounded, size: 13, color: theme.colorScheme.secondary),
          ],
        ),
      ),
    );
  }

  Widget _buildNavigationCard({
    required String title,
    required String subtitle,
    required String statusInfo,
    required bool isDark,
    required ThemeData theme,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkCardBg : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.secondary,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.colorShield.withAlpha(35),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                statusInfo,
                style: const TextStyle(color: AppTheme.colorShield, fontSize: 10, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 10),
            Icon(Icons.arrow_forward_ios_rounded, size: 14, color: theme.colorScheme.secondary),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required String value,
    required Color color,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkCardBg : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? AppTheme.darkCardBorder : AppTheme.lightCardBorder,
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(
              title,
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
                color: Color(0xFF9CA3AF),
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyView(String message, bool isDark, ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_open_rounded, size: 40, color: theme.colorScheme.secondary),
            const SizedBox(height: 10),
            Text(
              message,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: theme.colorScheme.secondary),
            ),
          ],
        ),
      ),
    );
  }
}
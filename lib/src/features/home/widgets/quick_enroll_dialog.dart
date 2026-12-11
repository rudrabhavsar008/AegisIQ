import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../models/access_log.dart';
import '../../../providers/devices_provider.dart';
import '../../../providers/students_provider.dart';
import '../../../theme/app_theme.dart';

class QuickEnrollDialog extends ConsumerStatefulWidget {
  final AccessLog log;

  const QuickEnrollDialog({super.key, required this.log});

  @override
  ConsumerState<QuickEnrollDialog> createState() => _QuickEnrollDialogState();
}

class _QuickEnrollDialogState extends ConsumerState<QuickEnrollDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _studentIdController;
  late final TextEditingController _nameController;
  String _selectedDepartment = 'Computer Engg.';
  int _selectedSem = 5;
  bool _isSubmitting = false;
  String? _errorMessage;

  final List<String> _departments = const [
    'Computer Engg.',
    'Information Technology',
    'Mechanical Engg.',
    'Civil Engg.',
    'Electrical Engg.',
  ];

  @override
  void initState() {
    super.initState();
    final rawEnroll = widget.log.enrollment.trim();
    final rawName = widget.log.name.trim();

    final initialId =
        (rawEnroll.toUpperCase() != 'UNKNOWN' &&
            rawEnroll.toUpperCase() != 'N/A' &&
            rawEnroll != widget.log.uid)
        ? rawEnroll
        : '';

    final initialName =
        (rawName.toUpperCase() != 'UNKNOWN' && rawName.toUpperCase() != 'N/A')
        ? rawName
        : '';

    _studentIdController = TextEditingController(text: initialId);
    _nameController = TextEditingController(text: initialName);

    if (widget.log.department.isNotEmpty &&
        _departments.contains(widget.log.department)) {
      _selectedDepartment = widget.log.department;
    }
    if (widget.log.sem > 0 && widget.log.sem <= 8) {
      _selectedSem = widget.log.sem;
    }
  }

  @override
  void dispose() {
    _studentIdController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  InputDecoration _buildInputDecoration({
    required String labelText,
    required String hintText,
    required bool isDark,
    required Color cardBorder,
    required Color mutedTextColor,
  }) {
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      hintStyle: TextStyle(
        fontSize: 13,
        color: isDark ? Colors.white38 : Colors.black38,
      ),
      labelStyle: TextStyle(color: mutedTextColor, fontSize: 13),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: true,
      fillColor: isDark ? const Color(0xFF0B0819) : Colors.grey.shade50,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.primaryPurple, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.colorDenied, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.colorDenied, width: 1.5),
      ),
    );
  }

  Future<void> _submitEnrollment() async {
    if (!_formKey.currentState!.validate()) return;

    final currentDevice = ref.read(currentDeviceProvider);
    if (currentDevice == null) {
      setState(() => _errorMessage = 'No active terminal selected.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref
          .read(studentsNotifierProvider.notifier)
          .quickEnrollStudent(
            deviceId: currentDevice.deviceId,
            sourceLog: widget.log,
            studentId: _studentIdController.text.trim(),
            name: _nameController.text.trim(),
            department: _selectedDepartment,
            sem: _selectedSem,
          );

      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception:', '').trim();
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final cardBg = isDark ? AppTheme.darkCardBg : Colors.white;
    final cardBorder = isDark
        ? AppTheme.darkCardBorder
        : AppTheme.lightCardBorder;
    final mutedTextColor = theme.colorScheme.secondary;

    final rawCardUid = widget.log.uid.isNotEmpty
        ? widget.log.uid
        : widget.log.enrollment;

    return AlertDialog(
      backgroundColor: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: cardBorder, width: 1.5),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      actionsPadding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.primaryPurple.withAlpha(30),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.person_add_alt_1_rounded,
              color: AppTheme.primaryPurple,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            'Quick Enroll Student',
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black87,
              fontWeight: FontWeight.w900,
              fontSize: 18,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0B0819)
                      : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cardBorder),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.nfc_rounded,
                      size: 16,
                      color: AppTheme.primaryPurple,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Card UID: $rawCardUid',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white70 : Colors.black87,
                          letterSpacing: 0.5,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.colorDenied.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.colorDenied.withAlpha(80),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: AppTheme.colorDenied,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            color: AppTheme.colorDenied,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              TextFormField(
                controller: _studentIdController,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                decoration: _buildInputDecoration(
                  labelText: 'Enrollment / Student ID',
                  hintText: 'e.g. 246400307017',
                  isDark: isDark,
                  cardBorder: cardBorder,
                  mutedTextColor: mutedTextColor,
                ),
                validator: (v) {
                  final text = v?.trim() ?? '';
                  if (text.isEmpty) return 'Please enter enrollment number';
                  if (text.toUpperCase() == 'N/A' ||
                      text.toUpperCase() == 'UNKNOWN') {
                    return 'Please enter a valid student enrollment number';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                decoration: _buildInputDecoration(
                  labelText: 'Student Full Name',
                  hintText: 'e.g. Bhavsar Rudra K.',
                  isDark: isDark,
                  cardBorder: cardBorder,
                  mutedTextColor: mutedTextColor,
                ),
                validator: (v) {
                  final text = v?.trim() ?? '';
                  if (text.isEmpty) return 'Please enter student name';
                  if (text.toUpperCase() == 'UNKNOWN' ||
                      text.toUpperCase() == 'N/A') {
                    return 'Please enter a valid student name';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              DropdownButtonFormField<String>(
                initialValue: _selectedDepartment,
                dropdownColor: cardBg,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                decoration: _buildInputDecoration(
                  labelText: 'Department',
                  hintText: 'Select Department',
                  isDark: isDark,
                  cardBorder: cardBorder,
                  mutedTextColor: mutedTextColor,
                ),
                items: _departments.map((dept) {
                  return DropdownMenuItem(
                    value: dept,
                    child: Text(dept, style: const TextStyle(fontSize: 13.5)),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedDepartment = val);
                },
              ),
              const SizedBox(height: 14),

              DropdownButtonFormField<int>(
                initialValue: _selectedSem,
                dropdownColor: cardBg,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                decoration: _buildInputDecoration(
                  labelText: 'Semester',
                  hintText: 'Select Semester',
                  isDark: isDark,
                  cardBorder: cardBorder,
                  mutedTextColor: mutedTextColor,
                ),
                items: List.generate(8, (i) => i + 1).map((sem) {
                  return DropdownMenuItem(
                    value: sem,
                    child: Text(
                      'Semester $sem',
                      style: const TextStyle(fontSize: 13.5),
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedSem = val);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting
              ? null
              : () => Navigator.of(context, rootNavigator: true).pop(false),
          child: Text(
            'Cancel',
            style: TextStyle(
              color: mutedTextColor,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryPurple,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: _isSubmitting ? null : _submitEnrollment,
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text(
                  'Enroll & Resolve All',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../providers/devices_provider.dart';
import '../../../providers/terminal_wifi_reconfig_provider.dart';
import '../../../theme/app_theme.dart';

class TerminalWifiReconfigSheet extends ConsumerStatefulWidget {
  final DeviceModel device;

  const TerminalWifiReconfigSheet({super.key, required this.device});

  static Future<void> show(BuildContext context, DeviceModel device) {
    return showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TerminalWifiReconfigSheet(device: device),
    );
  }

  @override
  ConsumerState<TerminalWifiReconfigSheet> createState() =>
      _TerminalWifiReconfigSheetState();
}

class _TerminalWifiReconfigSheetState
    extends ConsumerState<TerminalWifiReconfigSheet> {
  final _formKey = GlobalKey<FormState>();
  final _ssidController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reconfigState = ref.watch(wifiReconfigProvider);

    // Auto-dismiss on success after showing notification
    ref.listen<WifiReconfigState>(wifiReconfigProvider, (prev, next) {
      if (next.step == WifiReconfigStep.success) {
        final messenger = ScaffoldMessenger.of(context);
        final navigator = Navigator.of(context, rootNavigator: true);

        messenger.showSnackBar(
          const SnackBar(
            content: Text('Wi-Fi updated successfully!'),
            backgroundColor: AppTheme.colorEntry,
          ),
        );
        Future.delayed(const Duration(milliseconds: 600), () {
          if (!mounted) return;
          if (navigator.canPop()) {
            navigator.pop();
          }
        });
      }
    });

    return Container(
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF140D2D) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
                color: Colors.grey.withAlpha(100),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primaryPurple.withAlpha(35),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.wifi_protected_setup_rounded,
                  color: AppTheme.primaryPurple,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Update Terminal Wi-Fi',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '${widget.device.name} • ${widget.device.deviceId}',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Render active step
          if (reconfigState.step == WifiReconfigStep.instruction) ...[
            _buildInstructionCard(isDark),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryPurple,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(
                  Icons.bluetooth_searching,
                  color: Colors.white,
                  size: 20,
                ),
                label: const Text(
                  'Search for Terminal',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: () => ref
                    .read(wifiReconfigProvider.notifier)
                    .startTerminalScan(widget.device.deviceId),
              ),
            ),
          ] else if (reconfigState.step == WifiReconfigStep.scanning) ...[
            _buildStatusLoader(
              reconfigState.statusMessage ?? 'Scanning...',
              isDark,
            ),
          ] else if (reconfigState.step ==
              WifiReconfigStep.credentialsInput) ...[
            Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _ssidController,
                    style: TextStyle(
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                    decoration: InputDecoration(
                      labelText: 'New Wi-Fi SSID (2.4 GHz)',
                      prefixIcon: const Icon(Icons.wifi, size: 20),
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0B0819)
                          : Colors.grey.shade100,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter network SSID'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    style: TextStyle(
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Wi-Fi Password',
                      prefixIcon: const Icon(Icons.lock_outline, size: 20),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 20,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0B0819)
                          : Colors.grey.shade100,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    validator: (v) => (v == null || v.isEmpty)
                        ? 'Enter network password'
                        : null,
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryPurple,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        if (_formKey.currentState!.validate()) {
                          ref
                              .read(wifiReconfigProvider.notifier)
                              .pushWifiCredentials(
                                deviceId: widget.device.deviceId,
                                ssid: _ssidController.text.trim(),
                                password: _passwordController.text.trim(),
                              );
                        }
                      },
                      child: const Text(
                        'Push Credentials to Terminal',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (reconfigState.step == WifiReconfigStep.transmitting ||
              reconfigState.step == WifiReconfigStep.connecting) ...[
            _buildStatusLoader(
              reconfigState.statusMessage ?? 'Processing...',
              isDark,
            ),
          ] else if (reconfigState.step == WifiReconfigStep.error) ...[
            if (reconfigState.errorMessage == 'BLUETOOTH_OFF') ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.primaryPurple.withAlpha(25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.primaryPurple.withAlpha(80),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.bluetooth_disabled_rounded,
                      color: AppTheme.primaryPurple,
                      size: 24,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Bluetooth is turned off. Please turn on Bluetooth to scan for your terminal.',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryPurple,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(
                    Icons.bluetooth_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  label: const Text(
                    'Turn on Bluetooth',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onPressed: () async {
                    await openAppSettings();
                  },
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppTheme.primaryPurple),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => ref
                      .read(wifiReconfigProvider.notifier)
                      .startTerminalScan(widget.device.deviceId),
                  child: const Text('Retry Scan'),
                ),
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.colorDenied.withAlpha(25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.colorDenied.withAlpha(80)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: AppTheme.colorDenied,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        reconfigState.errorMessage ?? 'Operation failed.',
                        style: const TextStyle(
                          color: AppTheme.colorDenied,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppTheme.primaryPurple),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () =>
                      ref.read(wifiReconfigProvider.notifier).reset(),
                  child: const Text('Try Again'),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildInstructionCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0B0819) : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? Colors.white12 : Colors.black12),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: AppTheme.primaryPurple,
            size: 20,
          ),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              "Hold the BOOT button on the ESP32 for 2 seconds until the green LED blinks, then tap 'Search for Terminal'.",
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusLoader(String message, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Column(
          children: [
            const CircularProgressIndicator(
              color: AppTheme.primaryPurple,
              strokeWidth: 3,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../theme/app_theme.dart';
import '../../../providers/claim_token_provider.dart';
import '../../../providers/ble_provisioning_provider.dart';

class BleProvisioningWizard extends ConsumerStatefulWidget {
  const BleProvisioningWizard({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const BleProvisioningWizard(),
    );
  }

  @override
  ConsumerState<BleProvisioningWizard> createState() => _BleProvisioningWizardState();
}

class _BleProvisioningWizardState extends ConsumerState<BleProvisioningWizard> {
  final _ssidCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  int _currentStep = 0;

  @override
  void dispose() {
    _ssidCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokenState = ref.watch(activeClaimTokenProvider);
    final bleState = ref.watch(bleProvisioningProvider);
    final user = FirebaseAuth.instance.currentUser;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF120B27) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'PAIR NEW TERMINAL',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              )
            ],
          ),
          const SizedBox(height: 12),

          if (_currentStep == 0) ...[
            const Text(
              'Step 1: Generate a secure 10-minute claim token for this device.',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            // Replace the Step 1 token presentation inside BleProvisioningWizard build():
            tokenState.when(
              data: (token) {
                // If no token or existing token is expired, show the generate button
                if (token == null || token.isExpired) {
                  return Column(
                    children: [
                      if (token != null && token.isExpired)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8.0),
                          child: Text(
                            'Previous token expired. Please generate a new one.',
                            style: TextStyle(color: Colors.redAccent, fontSize: 12),
                          ),
                        ),
                      ElevatedButton(
                        onPressed: () => ref.read(activeClaimTokenProvider.notifier).generateNewToken(),
                        style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryPurple),
                        child: const Text('GENERATE CLAIM TOKEN', style: TextStyle(color: Colors.white)),
                      ),
                    ],
                  );
                }

                // Valid active token:
                return Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryPurple.withAlpha(25),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.primaryPurple),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'TOKEN: ${token.tokenId}',
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Expires in: ${token.expiresAt.difference(DateTime.now()).inMinutes}m',
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => ref.read(activeClaimTokenProvider.notifier).reset(),
                          child: const Text('Cancel / New Token', style: TextStyle(color: Colors.grey)),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            setState(() => _currentStep = 1);
                            ref.read(bleProvisioningProvider.notifier).startScan();
                          },
                          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryPurple),
                          child: const Text('NEXT: SCAN HARDWARE', style: TextStyle(color: Colors.white)),
                        ),
                      ],
                    ),
                  ],
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Text('Error: $err', style: const TextStyle(color: Colors.red)),
            )
          ] else if (_currentStep == 1) ...[
            const Text(
              'Step 2: Select your AegisIQ terminal (Hold BOOT for 5s if not advertising).',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            if (bleState.discoveredTerminals.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Column(
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(bleState.statusMessage, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    ],
                  ),
                ),
              )
            else
              ...bleState.discoveredTerminals.map(
                    (d) => ListTile(
                  leading: const Icon(Icons.bluetooth, color: AppTheme.primaryPurple),
                  title: Text(d.name.isEmpty ? 'AegisIQ Terminal' : d.name),
                  subtitle: Text(d.id, style: const TextStyle(fontSize: 11)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    ref.read(bleProvisioningProvider.notifier).selectTerminal(d);
                    setState(() => _currentStep = 2);
                  },
                ),
              ),
          ] else if (_currentStep == 2) ...[
            const Text(
              'Step 3: Enter local Wi-Fi credentials to complete terminal onboarding.',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _ssidCtrl,
              decoration: const InputDecoration(labelText: 'Wi-Fi SSID', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Wi-Fi Password', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            if (bleState.step == BleStep.connecting || bleState.step == BleStep.transporting) ...[
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 8),
              Center(child: Text(bleState.statusMessage, style: const TextStyle(fontSize: 12))),
            ] else if (bleState.step == BleStep.verified) ...[
              const Icon(Icons.check_circle, color: Colors.green, size: 48),
              const SizedBox(height: 8),
              Center(child: Text(bleState.statusMessage, style: const TextStyle(fontWeight: FontWeight.bold))),
            ] else ...[
              if (bleState.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(bleState.errorMessage!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
              ElevatedButton(
                onPressed: () {
                  final token = ref.read(activeClaimTokenProvider).value;
                  if (token == null || user == null) return;

                  ref.read(bleProvisioningProvider.notifier).provisionTerminal(
                    ssid: _ssidCtrl.text.trim(),
                    password: _passCtrl.text.trim(),
                    claimToken: token.tokenId,
                    ownerUid: user.uid,
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryPurple,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('PROVISION & CLAIM TERMINAL', style: TextStyle(color: Colors.white)),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
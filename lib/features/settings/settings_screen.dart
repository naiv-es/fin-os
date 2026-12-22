import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/state/fin_os_store.dart';
import '../../core/theme/fin_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});

  final FinOsStore store;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _usdRateCtrl;
  late TextEditingController _fireExpenseCtrl;
  late TextEditingController _ocrModelCtrl;
  late TextEditingController _ocrBaseCtrl;
  final _ocrKeyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final cfg = widget.store.config;
    _usdRateCtrl = TextEditingController(text: cfg.usdIdrRate.toString());
    _fireExpenseCtrl =
        TextEditingController(text: cfg.fireAnnualExpenseIdr.toString());
    _ocrModelCtrl = TextEditingController(text: cfg.ocrModel);
    _ocrBaseCtrl = TextEditingController(text: cfg.ocrBaseUrl);
  }

  @override
  void dispose() {
    _usdRateCtrl.dispose();
    _fireExpenseCtrl.dispose();
    _ocrModelCtrl.dispose();
    _ocrBaseCtrl.dispose();
    _ocrKeyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cfg = store.config;

    return CustomScrollView(
      slivers: [
        const SliverAppBar(
          floating: true,
          title: Text(
            'Security & Settings',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              // Security & Appearance
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Biometric App Lock'),
                      subtitle: const Text(
                        'Xiaomi 15T Fingerprint / iOS Face ID',
                      ),
                      value: cfg.biometricLockEnabled,
                      onChanged: (v) => store.updateConfig(
                        cfg.copyWith(biometricLockEnabled: v),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('AMOLED Dark Mode'),
                      subtitle: const Text('True OLED #0B0F14 surface'),
                      value: cfg.darkMode,
                      onChanged: (v) =>
                          store.updateConfig(cfg.copyWith(darkMode: v)),
                    ),
                    if (cfg.biometricLockEnabled) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.lock_outline_rounded),
                        title: const Text('Lock App Now'),
                        onTap: store.lockApp,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // FX & FIRE Settings
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'FX & FIRE Parameters',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _usdRateCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'USD/IDR Rate',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _fireExpenseCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Annual Expense (IDR)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonal(
                        onPressed: () {
                          store.updateConfig(
                            cfg.copyWith(
                              usdIdrRate: int.tryParse(_usdRateCtrl.text) ??
                                  cfg.usdIdrRate,
                              fireAnnualExpenseIdr:
                                  int.tryParse(_fireExpenseCtrl.text) ??
                                      cfg.fireAnnualExpenseIdr,
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Parameters saved')),
                          );
                        },
                        child: const Text('Save FX & FIRE Settings'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // BYOK OCR Vault
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'BYOK AI Receipt OCR Vault',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            store.hasOcrKey ? 'Key Stored' : 'Empty',
                            style: TextStyle(
                              fontSize: 12,
                              color: store.hasOcrKey
                                  ? FinColors.emerald
                                  : FinColors.muted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: cfg.ocrProvider,
                        decoration:
                            const InputDecoration(labelText: 'Provider'),
                        items: const [
                          DropdownMenuItem(
                            value: 'gemini',
                            child: Text('Google Gemini'),
                          ),
                          DropdownMenuItem(
                            value: 'openrouter',
                            child: Text('OpenRouter'),
                          ),
                          DropdownMenuItem(
                            value: 'openai',
                            child: Text('OpenAI-Compatible'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          final defaultUrl = switch (v) {
                            'gemini' =>
                              'https://generativelanguage.googleapis.com/v1beta',
                            'openrouter' => 'https://openrouter.ai/api/v1',
                            _ => 'https://api.openai.com/v1',
                          };
                          final defaultModel = switch (v) {
                            'gemini' => 'gemini-2.5-flash',
                            'openrouter' => 'google/gemini-2.5-flash',
                            _ => 'gpt-4o-mini',
                          };
                          _ocrBaseCtrl.text = defaultUrl;
                          _ocrModelCtrl.text = defaultModel;
                          store.updateConfig(
                            cfg.copyWith(
                              ocrProvider: v,
                              ocrBaseUrl: defaultUrl,
                              ocrModel: defaultModel,
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _ocrModelCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Vision Model ID'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _ocrBaseCtrl,
                        decoration:
                            const InputDecoration(labelText: 'API Base URL'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _ocrKeyCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'API Key (stored in OS Keystore/Keychain)',
                          hintText: 'Leave blank to keep existing key',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        onPressed: () async {
                          await store.updateConfig(
                            cfg.copyWith(
                              ocrModel: _ocrModelCtrl.text.trim(),
                              ocrBaseUrl: _ocrBaseCtrl.text.trim(),
                            ),
                          );
                          if (_ocrKeyCtrl.text.trim().isNotEmpty) {
                            await store.saveOcrApiKey(_ocrKeyCtrl.text);
                            _ocrKeyCtrl.clear();
                          }
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('OCR settings saved securely'),
                              ),
                            );
                          }
                        },
                        child: const Text('Save OCR Config & Key'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // AES-256-GCM Encrypted Backup & CSV Export
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Encrypted Backups & Data Ownership',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'SQLite local-first (Firestore-ready repository). Exports use AES-256-GCM + PBKDF2-SHA256.',
                        style: TextStyle(fontSize: 12, color: FinColors.muted),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () =>
                                  _showBackupDialog(context, store, false),
                              icon: const Icon(Icons.enhanced_encryption),
                              label: const Text('Encrypt Backup'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  _showBackupDialog(context, store, true),
                              icon: const Icon(Icons.restore_rounded),
                              label: const Text('Restore'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final csv = store.exportTransactionsCsv();
                          await Clipboard.setData(ClipboardData(text: csv));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Transactions CSV copied to clipboard',
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Copy Transactions CSV'),
                      ),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  Future<void> _showBackupDialog(
    BuildContext context,
    FinOsStore store,
    bool isRestore,
  ) async {
    final passCtrl = TextEditingController();
    final payloadCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isRestore ? 'Restore AES-256-GCM Backup' : 'Create Encrypted Backup',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Passphrase (min 6 chars)',
              ),
            ),
            if (isRestore) ...[
              const SizedBox(height: 10),
              TextField(
                controller: payloadCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Paste encrypted JSON envelope',
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                if (isRestore) {
                  await store.restoreEncryptedBackup(
                    payloadCtrl.text.trim(),
                    passCtrl.text,
                  );
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Backup decrypted & restored to SQLite'),
                      ),
                    );
                  }
                } else {
                  final encrypted =
                      await store.exportEncryptedBackup(passCtrl.text);
                  await Clipboard.setData(ClipboardData(text: encrypted));
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'AES-256-GCM encrypted backup copied to clipboard',
                        ),
                      ),
                    );
                  }
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Error: $e')),
                  );
                }
              }
            },
            child: Text(isRestore ? 'Decrypt & Restore' : 'Encrypt & Copy'),
          ),
        ],
      ),
    );
  }
}

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/models/finance_models.dart';
import '../../core/money/money_math.dart';
import '../../core/services/csv_importer_service.dart';
import '../../core/services/receipt_ocr_service.dart';
import '../../core/state/fin_os_store.dart';
import '../../core/theme/fin_theme.dart';

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key, required this.store});

  final FinOsStore store;

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  final _csvCtrl = TextEditingController();
  final _presetNameCtrl = TextEditingController(text: 'Custom Bank CSV');
  ParsedCsvPreview? _preview;
  int _dateCol = 0;
  int _descCol = 1;
  int? _amountCol = 2;
  int? _debitCol;
  int? _creditCol;
  bool _splitDebitCredit = false;
  bool _invertSign = false;
  String? _targetAccountId;
  bool _scanning = false;
  String? _statusMessage;

  @override
  void dispose() {
    _csvCtrl.dispose();
    _presetNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndScanReceipt(ImageSource source) async {
    final store = widget.store;
    if (!store.hasOcrKey) {
      setState(() {
        _statusMessage =
            'Set your BYOK Gemini / OpenRouter API key in Settings first.';
      });
      return;
    }

    setState(() {
      _scanning = true;
      _statusMessage = null;
    });

    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (xfile == null) {
        setState(() => _scanning = false);
        return;
      }
      final bytes = await xfile.readAsBytes();
      final parsed = await store.scanReceiptBytes(
        bytes: bytes,
        mimeType: xfile.mimeType ?? 'image/jpeg',
      );
      if (!mounted) return;
      setState(() => _scanning = false);
      await _showConfirmOcrSheet(context, store, parsed);
    } catch (e) {
      if (mounted) {
        setState(() {
          _scanning = false;
          _statusMessage = 'OCR error: $e';
        });
      }
    }
  }

  Future<void> _showConfirmOcrSheet(
    BuildContext context,
    FinOsStore store,
    ParsedReceipt parsed,
  ) async {
    final merchantCtrl = TextEditingController(text: parsed.merchant);
    final amountCtrl = TextEditingController(
      text: parsed.currency == CurrencyCode.idr
          ? parsed.amountMinor.toString()
          : (parsed.amountMinor / 100.0).toStringAsFixed(2),
    );
    var category = parsed.category;
    var accountId = store.snapshot.accounts.first.id;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Confirm Scanned Receipt',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              if (parsed.summary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  parsed.summary,
                  style: const TextStyle(fontSize: 12, color: FinColors.muted),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: merchantCtrl,
                decoration: const InputDecoration(labelText: 'Merchant'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Total (${parsed.currency.name.toUpperCase()})',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: accountId,
                decoration: const InputDecoration(labelText: 'Paid With'),
                items: store.snapshot.accounts
                    .map(
                      (a) => DropdownMenuItem(value: a.id, child: Text(a.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setModalState(() => accountId = v);
                },
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  final amt =
                      MoneyMath.parseToMinor(amountCtrl.text, parsed.currency);
                  if (amt == null || amt <= 0) return;
                  store.addTransaction(
                    accountId: accountId,
                    type: CashTxType.expense,
                    amountMinor: amt,
                    currency: parsed.currency,
                    category: category,
                    merchant: merchantCtrl.text,
                    date: parsed.date,
                    note: parsed.summary,
                    source: 'ocr',
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('Save Receipt Expense'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _inspectCsv() {
    final p = CsvImporterService.inspect(_csvCtrl.text, hasHeader: true);
    setState(() {
      _preview = p;
      _dateCol = 0;
      _descCol = p.headers.length > 1 ? 1 : 0;
      _amountCol = p.headers.length > 2 ? 2 : 0;
      _debitCol = p.headers.length > 2 ? 2 : 0;
      _creditCol = p.headers.length > 3 ? 3 : null;
      _statusMessage = p.rows.isEmpty
          ? 'No data rows detected.'
          : 'Detected ${p.rows.length} rows (${p.headers.length} columns). Map columns below.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final accounts = store.snapshot.accounts;
    final selectedAccId = _targetAccountId ??
        (accounts.isNotEmpty ? accounts.first.id : null);

    return CustomScrollView(
      slivers: [
        const SliverAppBar(
          floating: true,
          title: Text(
            'OCR & CSV Tools',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              if (_statusMessage != null) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _statusMessage!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: FinColors.cyan,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              // BYOK Receipt OCR Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.document_scanner_outlined,
                            color: FinColors.cyan,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'BYOK AI Receipt Scanner',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Chip(
                            label: Text(
                              store.hasOcrKey ? 'Key Ready' : 'No Key',
                              style: const TextStyle(fontSize: 11),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Provider: ${store.config.ocrProvider} (${store.config.ocrModel}). Your API key stays encrypted in Keystore/Keychain.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: FinColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _scanning
                                  ? null
                                  : () => _pickAndScanReceipt(
                                        ImageSource.camera,
                                      ),
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: Text(_scanning ? 'Scanning...' : 'Camera'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _scanning
                                  ? null
                                  : () => _pickAndScanReceipt(
                                        ImageSource.gallery,
                                      ),
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Gallery'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Indonesian Bank/E-Wallet CSV Importer Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.table_chart_outlined,
                            color: FinColors.emerald,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Indonesian CSV Statement Importer',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Supports Rp prefixes, dot thousands (1.250.000), comma decimals, Indonesian dates, and duplicate skipping. Zero fabricated headers.',
                        style: TextStyle(fontSize: 12, color: FinColors.muted),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _csvCtrl,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Paste CSV rows (with header)',
                          hintText:
                              'Tanggal,Keterangan,Jumlah\n22/12/2026,Kopi Kenangan,-Rp 38.000',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonal(
                              onPressed: _inspectCsv,
                              child: const Text('Inspect Columns'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () {
                              _csvCtrl.text =
                                  'Tanggal,Keterangan,Jumlah\n'
                                  '20/12/2026,Indomaret QRIS,-Rp 54.500\n'
                                  '21/12/2026,SPBU Pertamina,-Rp 120.000\n'
                                  '22/12/2026,Transfer Freelance,Rp 2.500.000';
                              _inspectCsv();
                            },
                            child: const Text('Load Demo'),
                          ),
                        ],
                      ),
                      if (_preview != null && _preview!.headers.isNotEmpty) ...[
                        const Divider(height: 24),
                        if (selectedAccId != null)
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: selectedAccId,
                            decoration:
                                const InputDecoration(labelText: 'Target Account'),
                            items: accounts
                                .map(
                                  (a) => DropdownMenuItem(
                                    value: a.id,
                                    child: Text(a.name),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _targetAccountId = v),
                          ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _ColDropdown(
                                label: 'Date Col',
                                headers: _preview!.headers,
                                value: _dateCol,
                                onChanged: (v) => setState(() => _dateCol = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ColDropdown(
                                label: 'Desc Col',
                                headers: _preview!.headers,
                                value: _descCol,
                                onChanged: (v) => setState(() => _descCol = v),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Split Debit / Credit columns'),
                          value: _splitDebitCredit,
                          onChanged: (v) =>
                              setState(() => _splitDebitCredit = v),
                        ),
                        if (!_splitDebitCredit)
                          _ColDropdown(
                            label: 'Amount Col',
                            headers: _preview!.headers,
                            value: _amountCol ?? 0,
                            onChanged: (v) => setState(() => _amountCol = v),
                          )
                        else
                          Row(
                            children: [
                              Expanded(
                                child: _ColDropdown(
                                  label: 'Debit Col',
                                  headers: _preview!.headers,
                                  value: _debitCol ?? 0,
                                  onChanged: (v) =>
                                      setState(() => _debitCol = v),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _ColDropdown(
                                  label: 'Credit Col',
                                  headers: _preview!.headers,
                                  value: _creditCol ?? 0,
                                  onChanged: (v) =>
                                      setState(() => _creditCol = v),
                                ),
                              ),
                            ],
                          ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Invert +/- sign (credit card CSV)'),
                          value: _invertSign,
                          onChanged: (v) => setState(() => _invertSign = v),
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: selectedAccId == null
                              ? null
                              : () async {
                                  final preset = CsvPreset(
                                    id: 'preset_${DateTime.now().microsecondsSinceEpoch}',
                                    name: _presetNameCtrl.text.trim(),
                                    delimiter: _preview!.delimiter,
                                    hasHeader: true,
                                    dateColumn: _dateCol,
                                    descriptionColumn: _descCol,
                                    amountColumn:
                                        _splitDebitCredit ? null : _amountCol,
                                    debitColumn:
                                        _splitDebitCredit ? _debitCol : null,
                                    creditColumn:
                                        _splitDebitCredit ? _creditCol : null,
                                    invertSign: _invertSign,
                                    defaultAccountId: selectedAccId,
                                  );
                                  final res = await store.importCsv(
                                    rawCsv: _csvCtrl.text,
                                    preset: preset,
                                  );
                                  setState(() {
                                    _statusMessage =
                                        'Imported ${res.transactions.length} transactions (${res.duplicateRows} duplicates, ${res.skippedRows} skipped).';
                                  });
                                },
                          child: Text(
                            'Import ${_preview!.rows.length} Rows into SQLite',
                          ),
                        ),
                      ],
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
}

class _ColDropdown extends StatelessWidget {
  const _ColDropdown({
    required this.label,
    required this.headers,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<String> headers;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final safeVal = value < headers.length ? value : 0;
    return DropdownButtonFormField<int>(
      isExpanded: true,
      initialValue: safeVal,
      decoration: InputDecoration(labelText: label),
      items: List.generate(
        headers.length,
        (i) => DropdownMenuItem(
          value: i,
          child: Text(headers[i], overflow: TextOverflow.ellipsis),
        ),
      ),
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

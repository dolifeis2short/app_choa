import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../widgets/common_widgets.dart';

/// Native Fin Tab 4 ("업로드·규칙"): BankSalad XLSX / Card CSV file upload
/// with automatic deduplication, upload history, and auto-classification rules.
class FinUploadRulesTab extends StatefulWidget {
  const FinUploadRulesTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.refreshToken,
    required this.onDataMutated,
  });

  final ChoaApiClient api;
  final bool isActive;
  final int refreshToken;
  final VoidCallback onDataMutated;

  @override
  State<FinUploadRulesTab> createState() => _FinUploadRulesTabState();
}

class _FinUploadRulesTabState extends State<FinUploadRulesTab> {
  final _keywordCtrl = TextEditingController();
  String _ruleCategory = kFinDefaultCategories.first;

  List<FinCategoryRule> _rules = const [];
  List<FinImportLogItem> _imports = const [];
  bool _loading = false;
  bool _loadedOnce = false;
  bool _uploading = false;
  bool _applyingRules = false;
  bool _addingRule = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant FinUploadRulesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!oldWidget.isActive && widget.isActive && !_loadedOnce) ||
        oldWidget.refreshToken != widget.refreshToken) {
      if (widget.isActive) _load();
    }
  }

  @override
  void dispose() {
    _keywordCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object?>([
        widget.api.getFinRules(),
        widget.api.getFinImports(),
      ]);
      if (!mounted) return;
      setState(() {
        _rules = results[0] as List<FinCategoryRule>;
        _imports = results[1] as List<FinImportLogItem>;
        _loadedOnce = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickAndUploadStatement() async {
    if (_uploading) return;
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'csv'],
      );
      if (picked.isEmpty || !mounted) return;
      final file = picked.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        setState(() => _error = '선택한 파일 내용을 읽지 못했습니다.');
        return;
      }

      setState(() {
        _uploading = true;
        _error = null;
        _notice = null;
      });

      final result = await widget.api.importFinStatement(
        filename: file.name,
        contentBase64: base64Encode(bytes),
      );
      if (!mounted) return;
      final parts = <String>[
        '총 ${result.totalRows}건',
        '신규 ${result.insertedRows}건',
        if (result.mergedRows > 0) '자동수집 병합 ${result.mergedRows}건',
        '중복 차단 ${result.skippedRows}건',
        if (result.autoClassified > 0) '자동분류 ${result.autoClassified}건',
        if (result.netWorthSaved > 0) '순자산 ${result.netWorthSaved}건',
      ];
      final alertPart = result.budgetAlerts.isNotEmpty
          ? ' · 경고: ${result.budgetAlerts.map((a) => '${a.category} ${a.ratioPct.toStringAsFixed(0)}%').join(', ')}'
          : '';
      setState(() {
        _notice = '${result.filename} 업로드 완료 (${parts.join(' · ')})$alertPart';
      });
      widget.onDataMutated();
      await _load();
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } catch (ex) {
      if (!mounted) return;
      setState(() => _error = '파일 업로드 중 오류가 발생했습니다: $ex');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _addRule() async {
    final kw = _keywordCtrl.text.trim();
    if (kw.isEmpty || _addingRule) return;
    setState(() {
      _addingRule = true;
      _error = null;
    });
    try {
      await widget.api.createFinRule(
        keyword: kw,
        category: _ruleCategory,
      );
      _keywordCtrl.clear();
      if (!mounted) return;
      setState(() => _notice = '규칙 "$kw" → $_ruleCategory 추가됨');
      await _load();
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _addingRule = false);
    }
  }

  Future<void> _deleteRule(FinCategoryRule rule) async {
    try {
      await widget.api.deleteFinRule(rule.id);
      if (!mounted) return;
      setState(() {
        _rules = _rules.where((r) => r.id != rule.id).toList();
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    }
  }

  Future<void> _applyRules() async {
    if (_applyingRules) return;
    setState(() {
      _applyingRules = true;
      _error = null;
    });
    try {
      final res = await widget.api.applyFinRules();
      if (!mounted) return;
      setState(() {
        _notice = '미분류 ${res.scanned}건 검사 → ${res.updated}건 자동 분류 완료';
      });
      if (res.updated > 0) {
        widget.onDataMutated();
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _applyingRules = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          if (_error != null) ...[
            StatusBanner(message: _error!, isError: true),
            const SizedBox(height: 10),
          ],
          if (_notice != null) ...[
            StatusBanner(message: _notice!),
            const SizedBox(height: 10),
          ],

          // Excel / CSV statement upload card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.file_upload_outlined,
                        size: 20,
                        color: cs.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '명세서 엑셀 · CSV 업로드',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '뱅크샐러드 엑셀(.xlsx) 또는 카드사 명세서(.csv)를 선택하면 기존 [자동수집] 알림 거래와 같은 날짜·금액·유사 가맹점을 자동 병합하고 중복 거래를 차단합니다.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _uploading ? null : _pickAndUploadStatement,
                    icon: _uploading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(
                      _uploading ? '업로드 · 분석 중...' : '엑셀(.xlsx) / CSV 파일 선택',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Auto-classification rules card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '자동 분류 규칙 (${_rules.length})',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _applyingRules ? null : _applyRules,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                        label: Text(
                          _applyingRules ? '적용 중...' : '미분류 일괄 적용',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: TextField(
                          controller: _keywordCtrl,
                          decoration: const InputDecoration(
                            hintText: '가맹점 키워드 (예: 스타벅스)',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 4,
                        child: DropdownButtonFormField<String>(
                          initialValue: _ruleCategory,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          items: [
                            for (final c in kFinDefaultCategories)
                              DropdownMenuItem(
                                value: c,
                                child: Text(
                                  c,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _ruleCategory = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        tooltip: '규칙 추가',
                        onPressed: _addingRule ? null : _addRule,
                        icon: const Icon(Icons.add_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_rules.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        '등록된 규칙이 없습니다.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final r in _rules)
                          InputChip(
                            label: Text(
                              '${r.keyword} → ${r.category}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            onDeleted: () => _deleteRule(r),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Upload history card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '최근 업로드 이력 (${_imports.length})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_imports.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        '업로드 이력이 없습니다.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    for (final imp in _imports)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    imp.filename,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${imp.periodStart ?? '-'} ~ ${imp.periodEnd ?? '-'} · 신규 ${imp.insertedRows}건${imp.mergedRows > 0 ? ' · 병합 ${imp.mergedRows}건' : ''} / 중복 ${imp.skippedRows}건',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

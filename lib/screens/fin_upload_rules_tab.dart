import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/fin_models.dart';
import '../services/card_notification_bridge.dart';
import '../services/choa_api_client.dart';
import '../widgets/common_widgets.dart';

/// Native Fin Tab 4 ("업로드·규칙"): Hana Card push notification auto-capture,
/// BankSalad XLSX / Card CSV file upload with deduplication, and classification rules.
class FinUploadRulesTab extends StatefulWidget {
  const FinUploadRulesTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.refreshToken,
    required this.onDataMutated,
    this.availableCategories = const [],
  });

  final ChoaApiClient api;
  final bool isActive;
  final int refreshToken;
  final VoidCallback onDataMutated;
  final List<String> availableCategories;

  @override
  State<FinUploadRulesTab> createState() => _FinUploadRulesTabState();
}

class _FinUploadRulesTabState extends State<FinUploadRulesTab>
    with WidgetsBindingObserver {
  final _keywordCtrl = TextEditingController();
  final _ruleSearchCtrl = TextEditingController();
  final _notifBridge = CardNotificationBridge();
  String _ruleCategory = 'ALL';
  String _ruleFilterCategory = 'ALL';
  String _ruleSearchQuery = '';

  List<String> get _effectiveCategories =>
      widget.availableCategories.isNotEmpty
          ? widget.availableCategories
          : kFinDefaultCategories;

  List<FinCategoryRule> _rules = const [];
  List<FinImportLogItem> _imports = const [];
  FinNotificationLogsResponse _notifLogs = FinNotificationLogsResponse.empty;
  CardNotificationDeviceStatus _deviceNotif =
      CardNotificationDeviceStatus.unsupported;

  bool _loading = false;
  bool _loadedOnce = false;
  bool _uploading = false;
  bool _applyingRules = false;
  bool _addingRule = false;
  bool _configuringNotif = false;
  bool _testingNotif = false;
  bool _flushingQueue = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive) _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isActive) {
      _refreshDeviceNotifStatus(flushIfEnabled: true);
    }
  }

  @override
  void didUpdateWidget(covariant FinUploadRulesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = oldWidget.refreshToken != widget.refreshToken;
    if (widget.isActive) {
      if ((!oldWidget.isActive && !_loadedOnce) || changed) {
        _load();
      }
    } else if (changed) {
      _loadedOnce = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keywordCtrl.dispose();
    _ruleSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshDeviceNotifStatus({bool flushIfEnabled = false}) async {
    var status = await _notifBridge.getStatus();
    if (flushIfEnabled && status.supported && status.enabled && status.pendingCount > 0) {
      status = await _notifBridge.flushQueue();
    }
    if (!mounted) return;
    setState(() => _deviceNotif = status);
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final deviceFuture = _notifBridge.getStatus();
      final rulesFuture = widget.api.getFinRules();
      final importsFuture = widget.api.getFinImports();
      final logsFuture = widget.api
          .getFinNotificationLogs(limit: 15)
          .catchError((_) => FinNotificationLogsResponse.empty);

      final results = await Future.wait<Object?>([
        rulesFuture,
        importsFuture,
        logsFuture,
        deviceFuture,
      ]);
      if (!mounted) return;
      final deviceStatus = results[3] as CardNotificationDeviceStatus;
      setState(() {
        _rules = results[0] as List<FinCategoryRule>;
        _imports = results[1] as List<FinImportLogItem>;
        _notifLogs = results[2] as FinNotificationLogsResponse;
        _deviceNotif = deviceStatus;
        _loadedOnce = true;
      });
      if (deviceStatus.supported &&
          deviceStatus.enabled &&
          deviceStatus.pendingCount > 0) {
        final flushed = await _notifBridge.flushQueue();
        if (mounted) {
          setState(() => _deviceNotif = flushed);
        }
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleAutoCapture(bool enable) async {
    if (_configuringNotif) return;
    setState(() {
      _configuringNotif = true;
      _error = null;
      _notice = null;
    });
    try {
      String? newToken;
      if (enable && (!_deviceNotif.hasToken || !_notifLogs.token.hasToken)) {
        final issued = await widget.api.issueFinNotificationToken(
          label: 'Galaxy S24',
        );
        newToken = issued.token;
      }
      final updated = await _notifBridge.configure(
        enabled: enable,
        endpointUrl: '${AppConfig.finBaseUrl}/api/fin/notifications/ingest',
        ingestToken: newToken,
      );
      if (!mounted) return;
      setState(() {
        _deviceNotif = updated;
        if (enable) {
          _notice = updated.permissionGranted
              ? '하나카드 알림 자동 수집이 활성화되었습니다. (결제·취소 즉시 저장, 할인·광고 제외)'
              : '토큰 연동 완료! 아래 [알림 접근 설정]에서 choa.info를 켜 주세요.';
        } else {
          _notice = '하나카드 알림 자동 수집을 일시 중지했습니다.';
        }
      });
      final logs = await widget.api
          .getFinNotificationLogs(limit: 15)
          .catchError((_) => _notifLogs);
      if (mounted) setState(() => _notifLogs = logs);
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _configuringNotif = false);
    }
  }

  Future<void> _toggleIncludeSms(bool includeSms) async {
    if (_configuringNotif) return;
    setState(() => _configuringNotif = true);
    try {
      final updated = await _notifBridge.configure(includeSms: includeSms);
      if (!mounted) return;
      setState(() {
        _deviceNotif = updated;
        _notice = includeSms
            ? '하나카드 승인 문자(SMS)도 함께 감지합니다.'
            : '하나페이 · 하나카드 앱 푸시만 감지합니다.';
      });
    } finally {
      if (mounted) setState(() => _configuringNotif = false);
    }
  }

  Future<void> _flushPendingQueue() async {
    if (_flushingQueue) return;
    setState(() {
      _flushingQueue = true;
      _error = null;
    });
    try {
      final updated = await _notifBridge.flushQueue();
      final logs = await widget.api
          .getFinNotificationLogs(limit: 15)
          .catchError((_) => _notifLogs);
      if (!mounted) return;
      setState(() {
        _deviceNotif = updated;
        _notifLogs = logs;
        _notice = updated.pendingCount == 0
            ? '대기 중인 알림 전송을 완료했습니다.'
            : '남은 대기 알림 ${updated.pendingCount}건 (${updated.lastEventResult})';
      });
      widget.onDataMutated();
    } finally {
      if (mounted) setState(() => _flushingQueue = false);
    }
  }

  Future<void> _runSampleHanaTest() async {
    if (_testingNotif) return;
    setState(() {
      _testingNotif = true;
      _error = null;
      _notice = null;
    });
    try {
      final now = DateTime.now();
      final mm = now.month.toString().padLeft(2, '0');
      final dd = now.day.toString().padLeft(2, '0');
      final hh = now.hour.toString().padLeft(2, '0');
      final mi = now.minute.toString().padLeft(2, '0');
      final ts = now.millisecondsSinceEpoch;

      final payRes = await widget.api.ingestFinNotification(
        packageName: 'com.hanaskcard.paycla',
        appLabel: '하나카드',
        title: '(결제) 12,800원',
        body: '쿠팡(쿠페이) / 신용(일시불,3*4*) / $mm.$dd $hh:$mi / 누적이용금액 179,590원',
        postedAtMs: ts,
      );
      final cancelRes = await widget.api.ingestFinNotification(
        packageName: 'com.hanaskcard.paycla',
        appLabel: '하나카드',
        title: '(결제취소) -12,800원',
        body: '쿠팡(쿠페이) / 신용(일시불,3*4*) / $mm.$dd $hh:$mi / 누적이용금액 166,790원',
        postedAtMs: ts + 1500,
      );
      final logs = await widget.api
          .getFinNotificationLogs(limit: 15)
          .catchError((_) => _notifLogs);
      if (!mounted) return;
      setState(() {
        _notifLogs = logs;
        _notice = '테스트 완료 (결제+취소 순액 0원): ${cancelRes.message.isNotEmpty ? cancelRes.message : payRes.message}';
      });
      if (payRes.status == 'inserted' || cancelRes.status == 'inserted') {
        widget.onDataMutated();
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _testingNotif = false);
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
    if (_ruleCategory == 'ALL' || _ruleCategory.trim().isEmpty) {
      setState(() {
        _error = '규칙을 추가할 카테고리를 선택해 주세요.';
      });
      return;
    }
    setState(() {
      _addingRule = true;
      _error = null;
    });
    try {
      final res = await widget.api.createFinRule(
        keyword: kw,
        category: _ruleCategory,
      );
      _keywordCtrl.clear();
      if (!mounted) return;
      final appliedPart = res.appliedCount > 0
          ? ' (기존 거래 ${res.appliedCount}건 DB 자동 반영)'
          : '';
      setState(() => _notice = '규칙 "$kw" → $_ruleCategory 저장 완료$appliedPart');
      if (res.appliedCount > 0) {
        widget.onDataMutated();
      }
      await _load();
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _addingRule = false);
    }
  }

  Future<void> _editRuleDialog(FinCategoryRule rule) async {
    final kwCtrl = TextEditingController(text: rule.keyword);
    final cats = <String>[
      ..._effectiveCategories,
      if (!_effectiveCategories.contains(rule.category)) rule.category,
    ];
    String selectedCat = rule.category;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('자동 분류 규칙 수정'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: kwCtrl,
                decoration: const InputDecoration(
                  labelText: '가맹점 키워드',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedCat,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '적용 카테고리',
                  isDense: true,
                ),
                items: [
                  for (final c in cats)
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedCat = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('저장 및 DB 반영'),
            ),
          ],
        ),
      ),
    );

    final nextKw = kwCtrl.text.trim();
    kwCtrl.dispose();
    if (saved != true || !mounted || nextKw.isEmpty) return;

    setState(() => _error = null);
    try {
      final res = await widget.api.updateFinRule(
        id: rule.id,
        keyword: nextKw,
        category: selectedCat,
      );
      if (!mounted) return;
      final appliedPart = res.appliedCount > 0
          ? ' (기존 거래 ${res.appliedCount}건 DB 자동 반영)'
          : ' (기존 변경 대상 없음)';
      setState(
        () => _notice = '규칙 "$nextKw" → $selectedCat 수정 완료$appliedPart',
      );
      if (res.appliedCount > 0) {
        widget.onDataMutated();
      }
      await _load();
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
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
        _notice = '전체 ${res.scanned}건 검사 → ${res.updated}건 자동 분류 완료';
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

  (String, Color) _notifStatusStyle(FinNotificationLogItem item, ColorScheme cs) {
    switch (item.status) {
      case 'inserted':
        return (
          item.eventKind == 'cancel' ? '취소반영' : '자동저장',
          const Color(0xFF059669),
        );
      case 'discount_applied':
        return ('할인차감', cs.primary);
      case 'discount_unmatched':
        return ('할인대기', const Color(0xFFD97706));
      case 'duplicate':
        return ('중복차단', cs.onSurfaceVariant);
      default:
        return (
          item.eventKind == 'ad' ? '광고무시' : '무시됨',
          cs.onSurfaceVariant,
        );
    }
  }

  Widget _buildCardNotificationCard(ThemeData theme, ColorScheme cs) {
    final permGranted = _deviceNotif.permissionGranted;
    final stats = _notifLogs.stats;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.notifications_active_outlined,
                  size: 20,
                  color: cs.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '하나카드 알림 자동 수집',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (permGranted
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    !_deviceNotif.supported
                        ? 'Android 전용'
                        : permGranted
                            ? '알림 접근 허용됨'
                            : '권한 필요',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: permGranted
                          ? const Color(0xFF059669)
                          : const Color(0xFFD97706),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '하나페이 · 하나카드 결제/결제취소 알림을 백그라운드에서 감지해 즉시 DB에 저장합니다. 할인(예정/취소)·광고 알림은 자동 제외됩니다.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                '결제 · 취소 알림 자동 저장',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                _deviceNotif.enabled && _deviceNotif.hasToken
                    ? '토큰 연결됨 · 백그라운드 대기 중'
                    : '켜면 서버 전용 토큰을 자동 발급해 연동합니다',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
              value: _deviceNotif.enabled,
              onChanged: _configuringNotif ? null : _toggleAutoCapture,
            ),
            if (_deviceNotif.supported)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  '하나카드 SMS 문자 알림도 포함',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                value: _deviceNotif.includeSms,
                onChanged: _configuringNotif ? null : _toggleIncludeSms,
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_deviceNotif.supported)
                  OutlinedButton.icon(
                    onPressed: () async {
                      await _notifBridge.openPermissionSettings();
                    },
                    icon: const Icon(Icons.settings_outlined, size: 16),
                    label: const Text('알림 접근 설정', style: TextStyle(fontSize: 12)),
                  ),
                if (_deviceNotif.supported && !permGranted)
                  OutlinedButton.icon(
                    onPressed: () async {
                      await _notifBridge.openAppDetailsSettings();
                    },
                    icon: const Icon(Icons.security_outlined, size: 16),
                    label: const Text('S24 제한된 설정', style: TextStyle(fontSize: 12)),
                  ),
                if (_deviceNotif.pendingCount > 0)
                  FilledButton.tonalIcon(
                    onPressed: _flushingQueue ? null : _flushPendingQueue,
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: Text(
                      _flushingQueue
                          ? '전송 중...'
                          : '대기열 재전송 (${_deviceNotif.pendingCount})',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                TextButton.icon(
                  onPressed: _testingNotif ? null : _runSampleHanaTest,
                  icon: const Icon(Icons.science_outlined, size: 16),
                  label: Text(
                    _testingNotif ? '테스트 중...' : '결제+취소 테스트',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            if (_deviceNotif.supported && !permGranted) ...[
              const SizedBox(height: 8),
              Text(
                '※ Galaxy S24에서 스위치가 비활성화면 [S24 제한된 설정] → 우측 상단 ⋮ → "제한된 설정 허용"을 먼저 눌러 주세요.',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: const Color(0xFFD97706),
                ),
              ),
            ],
            if (stats.total > 0 || _deviceNotif.lastEventResult.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '결제 ${stats.paymentCount}건',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '취소 ${stats.cancelCount}건',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '할인·광고 제외 ${stats.ignoredCount}건',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ],
            if (_notifLogs.items.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Divider(height: 1),
              const SizedBox(height: 8),
              for (final item in _notifLogs.items.take(6)) ...[
                Builder(
                  builder: (_) {
                    final (label, color) = _notifStatusStyle(item, cs);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title.isNotEmpty ? item.title : '(제목 없음)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (item.detailMessage.isNotEmpty)
                                  Text(
                                    item.detailMessage,
                                    maxLines: 2,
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
                    );
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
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

          // Hana Card automatic notification capture card
          _buildCardNotificationCard(theme, cs),
          const SizedBox(height: 12),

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
                          _applyingRules ? '적용 중...' : '전체 일괄 적용',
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
                          key: ValueKey<String>(_ruleCategory),
                          initialValue: _ruleCategory == 'ALL' ||
                                  _effectiveCategories.contains(_ruleCategory)
                              ? _ruleCategory
                              : 'ALL',
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: 'ALL',
                              child: Text(
                                '전체',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5),
                              ),
                            ),
                            for (final c in _effectiveCategories)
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
                            if (v != null) {
                              setState(() {
                                _ruleCategory = v;
                                _ruleFilterCategory = v;
                              });
                            }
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
                  Builder(
                    builder: (_) {
                      final countMap = <String, int>{};
                      for (final r in _rules) {
                        countMap[r.category] =
                            (countMap[r.category] ?? 0) + 1;
                      }
                      final orderedCats = <String>[
                        ..._effectiveCategories,
                        for (final c in countMap.keys)
                          if (!_effectiveCategories.contains(c)) c,
                      ];
                      final activeFilter =
                          _ruleFilterCategory == 'ALL' ||
                              countMap.containsKey(_ruleFilterCategory) ||
                              _effectiveCategories.contains(
                                _ruleFilterCategory,
                              )
                          ? _ruleFilterCategory
                          : 'ALL';

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: FilterChip(
                                    selected: activeFilter == 'ALL',
                                    showCheckmark: false,
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      '전체 (${_rules.length})',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    onSelected: (_) => setState(() {
                                      _ruleFilterCategory = 'ALL';
                                      _ruleCategory = 'ALL';
                                    }),
                                  ),
                                ),
                                for (final c in orderedCats)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: FilterChip(
                                      selected: activeFilter == c,
                                      showCheckmark: false,
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        '$c (${countMap[c] ?? 0})',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      onSelected: (_) => setState(() {
                                        _ruleFilterCategory = c;
                                        if (_effectiveCategories.contains(c)) {
                                          _ruleCategory = c;
                                        }
                                      }),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: SizedBox(
                              width: 165,
                              child: TextField(
                                controller: _ruleSearchCtrl,
                                onChanged: (v) => setState(
                                  () => _ruleSearchQuery = v.trim(),
                                ),
                                style: const TextStyle(fontSize: 12.5),
                                decoration: InputDecoration(
                                  hintText: '규칙 검색...',
                                  hintStyle: const TextStyle(fontSize: 12.5),
                                  isDense: true,
                                  prefixIcon: const Icon(
                                    Icons.search_rounded,
                                    size: 16,
                                  ),
                                  prefixIconConstraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  suffixIcon: _ruleSearchQuery.isNotEmpty
                                      ? IconButton(
                                          tooltip: '검색어 지우기',
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 28,
                                            minHeight: 28,
                                          ),
                                          onPressed: () {
                                            _ruleSearchCtrl.clear();
                                            setState(
                                              () => _ruleSearchQuery = '',
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 15,
                                          ),
                                        )
                                      : null,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 7,
                                  ),
                                ),
                              ),
                            ),
                          ),
                            const SizedBox(height: 10),
                            Builder(
                              builder: (_) {
                                final q = _ruleSearchQuery.toLowerCase();
                                final filtered = _rules.where((r) {
                                  if (activeFilter != 'ALL' &&
                                      r.category != activeFilter) {
                                    return false;
                                  }
                                  if (q.isNotEmpty &&
                                      !r.keyword.toLowerCase().contains(q) &&
                                      !r.category.toLowerCase().contains(q)) {
                                    return false;
                                  }
                                  return true;
                                }).toList();

                                if (filtered.isEmpty) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                      child: Text(
                                        _rules.isEmpty
                                            ? '등록된 규칙이 없습니다.'
                                            : '선택한 조건에 일치하는 규칙이 없습니다.',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                      ),
                                    );
                                  }
                                  return Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final r in filtered)
                                        InputChip(
                                          label: Text(
                                            '${r.keyword} → ${r.category}',
                                            style: const TextStyle(fontSize: 12),
                                          ),
                                          tooltip: '탭하여 규칙 수정 및 DB 자동 반영',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _editRuleDialog(r),
                                          onDeleted: () => _deleteRule(r),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          );
                        },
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

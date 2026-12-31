import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/doc_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import '../widgets/doc_category_manager_sheet.dart';
import 'doc_reader_screen.dart';

/// Native Doc Tab 1 ("피드"): Searchable post & memo feed with quick-note sheet,
/// status/category/tag filters, card/compact toggle, and native markdown reader.
class DocFeedTab extends StatefulWidget {
  const DocFeedTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.refreshToken,
    required this.selectedCategory,
    required this.selectedTag,
    required this.onCategoryChanged,
    required this.onClearTag,
    this.onNewPost,
    required this.onEditPost,
    required this.onDataMutated,
    this.onCategoriesUpdated,
    this.onCategoriesManaged,
  });

  final ChoaApiClient api;
  final bool isActive;
  final int refreshToken;
  final String selectedCategory;
  final String selectedTag;
  final ValueChanged<String> onCategoryChanged;
  final VoidCallback onClearTag;
  final VoidCallback? onNewPost;
  final ValueChanged<DocPostItem> onEditPost;
  final VoidCallback onDataMutated;
  final ValueChanged<List<String>>? onCategoriesUpdated;
  final ValueChanged<DocCategoryManagerResult>? onCategoriesManaged;

  @override
  State<DocFeedTab> createState() => _DocFeedTabState();
}

class _DocFeedTabState extends State<DocFeedTab> {
  static const _docAccent = ChoaColors.primary;
  static const int _pageSize = 10;

  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  String _statusFilter = 'all'; // all | published | draft | public | private | pinned
  String _activePreset = ''; // '' | '1d' | '7d' | '1m'
  String _selectedMonth = ''; // '' (전체) or YYYY-MM
  String _dateFrom = ''; // YYYY-MM-DD
  String _dateTo = ''; // YYYY-MM-DD
  DateTime? _pillWindowStart;
  int _page = 1;
  bool _compactView = false;

  DocPostsResponse? _data;
  bool _loading = false;
  bool _loadedOnce = false;
  int _lastLoadedRefreshToken = -1;
  String? _error;

  bool get _hasActiveFilters =>
      widget.selectedCategory != '전체' ||
      widget.selectedTag.isNotEmpty ||
      _statusFilter != 'all' ||
      _activePreset.isNotEmpty ||
      _selectedMonth.isNotEmpty ||
      _dateFrom.isNotEmpty ||
      _dateTo.isNotEmpty ||
      _searchCtrl.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant DocFeedTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final categoryOrTagChanged =
        oldWidget.selectedCategory != widget.selectedCategory ||
            oldWidget.selectedTag != widget.selectedTag;
    final filtersChanged =
        categoryOrTagChanged || oldWidget.refreshToken != widget.refreshToken;
    if (categoryOrTagChanged) {
      _page = 1;
    }
    final becameActive = !oldWidget.isActive && widget.isActive;
    final staleToken = _lastLoadedRefreshToken != widget.refreshToken;
    if ((becameActive && (!_loadedOnce || staleToken)) ||
        (filtersChanged && widget.isActive)) {
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  DateTime _todayKst() {
    final kst = DateTime.now().toUtc().add(const Duration(hours: 9));
    return DateTime(kst.year, kst.month, kst.day);
  }

  String _formatDateYmd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  DateTime _shiftMonthsDate(DateTime base, int deltaMonths) {
    final firstOfTarget = DateTime(base.year, base.month + deltaMonths, 1);
    final lastDayOfTarget =
        DateTime(firstOfTarget.year, firstOfTarget.month + 1, 0).day;
    return DateTime(
      firstOfTarget.year,
      firstOfTarget.month,
      base.day <= lastDayOfTarget ? base.day : lastDayOfTarget,
    );
  }

  DateTime _resolvePillWindowStart({int count = 2}) {
    final today = _todayKst();
    final span = count - 1;
    final defaultStart = today.subtract(Duration(days: span));
    final curStart = _pillWindowStart ?? defaultStart;
    final curEnd = curStart.add(Duration(days: span));

    final fromDt = _dateFrom.isNotEmpty ? DateTime.tryParse(_dateFrom) : null;
    final toDt = _dateTo.isNotEmpty ? DateTime.tryParse(_dateTo) : null;

    DateTime nextStart;
    if (fromDt == null && toDt == null) {
      if (RegExp(r'^\d{4}-\d{2}$').hasMatch(_selectedMonth)) {
        final parts = _selectedMonth.split('-');
        final y = int.tryParse(parts[0]) ?? today.year;
        final m = int.tryParse(parts[1]) ?? today.month;
        final monthEnd = DateTime(y, m + 1, 0);
        nextStart = monthEnd.subtract(Duration(days: span));
      } else {
        nextStart = defaultStart;
      }
    } else if (fromDt != null && toDt != null) {
      final f = DateTime(fromDt.year, fromDt.month, fromDt.day);
      final t = DateTime(toDt.year, toDt.month, toDt.day);
      if (f == t) {
        if (f.isBefore(curStart)) {
          nextStart = f;
        } else if (f.isAfter(curEnd)) {
          nextStart = f.subtract(Duration(days: span));
        } else {
          nextStart = curStart;
        }
      } else if (t.subtract(Duration(days: span)) == f) {
        nextStart = f;
      } else {
        nextStart = t.subtract(Duration(days: span));
      }
    } else if (fromDt != null) {
      nextStart = DateTime(fromDt.year, fromDt.month, fromDt.day);
    } else {
      final t = DateTime(toDt!.year, toDt.month, toDt.day);
      nextStart = t.subtract(Duration(days: span));
    }
    _pillWindowStart = nextStart;
    return nextStart;
  }

  List<DateTime> _recentDaysKst({int count = 2}) {
    final start = _resolvePillWindowStart(count: count);
    return List<DateTime>.generate(
      count,
      (i) => start.add(Duration(days: i)),
    );
  }

  String _shiftMonth(String ym, int delta) {
    final now = _todayKst();
    var y = now.year;
    var m = now.month;
    if (RegExp(r'^\d{4}-\d{2}$').hasMatch(ym)) {
      final parts = ym.split('-');
      y = int.tryParse(parts[0]) ?? y;
      m = int.tryParse(parts[1]) ?? m;
    }
    final d = DateTime(y, m + delta, 1);
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
  }

  String _dateLabel() {
    if (_activePreset == '1d') return '1일';
    if (_activePreset == '7d') return '1주일';
    if (_activePreset == '1m') return '1달';
    if (_dateFrom.isNotEmpty || _dateTo.isNotEmpty) {
      if (_dateFrom.isNotEmpty && _dateTo.isNotEmpty) {
        return _dateFrom == _dateTo
            ? _dateFrom.substring(5)
            : '${_dateFrom.substring(5)}~${_dateTo.substring(5)}';
      }
      return _dateFrom.isNotEmpty
          ? '${_dateFrom.substring(5)}~'
          : '~${_dateTo.substring(5)}';
    }
    if (RegExp(r'^\d{4}-\d{2}$').hasMatch(_selectedMonth)) {
      final parts = _selectedMonth.split('-');
      final m = int.tryParse(parts[1]) ?? 1;
      return '${parts[0].substring(2)}.$m월';
    }
    return '전체';
  }

  void _applyPreset(String preset) {
    final today = _todayKst();
    final todayYmd = _formatDateYmd(today);
    setState(() {
      _activePreset = preset;
      _selectedMonth = '';
      if (preset == '1d') {
        _dateFrom = todayYmd;
        _dateTo = todayYmd;
      } else if (preset == '7d') {
        _dateFrom = _formatDateYmd(today.subtract(const Duration(days: 6)));
        _dateTo = todayYmd;
      } else if (preset == '1m') {
        _dateFrom = _formatDateYmd(_shiftMonthsDate(today, -1));
        _dateTo = todayYmd;
      } else {
        _dateFrom = '';
        _dateTo = '';
      }
      _page = 1;
    });
    _load(targetPage: 1);
  }

  void _toggleQuickDay(DateTime day) {
    final ymd = _formatDateYmd(day);
    final alreadySelected = _dateFrom == ymd && _dateTo == ymd;
    setState(() {
      if (alreadySelected) {
        _activePreset = '';
        _selectedMonth = '';
        _dateFrom = '';
        _dateTo = '';
      } else {
        _activePreset = '1d';
        _selectedMonth = '';
        _dateFrom = ymd;
        _dateTo = ymd;
      }
      _page = 1;
    });
    _load(targetPage: 1);
  }

  void _stepMonth(int delta) {
    final today = _todayKst();
    if (_activePreset == '1d') {
      final anchor = DateTime.tryParse(_dateTo.isNotEmpty ? _dateTo : _dateFrom) ?? today;
      final next = anchor.add(Duration(days: delta));
      final ymd = _formatDateYmd(next);
      setState(() {
        _selectedMonth = '';
        _dateFrom = ymd;
        _dateTo = ymd;
        _page = 1;
      });
      _load(targetPage: 1);
      return;
    }
    if (_activePreset == '7d') {
      final end = DateTime.tryParse(_dateTo) ?? today;
      final start = DateTime.tryParse(_dateFrom) ?? end.subtract(const Duration(days: 6));
      setState(() {
        _selectedMonth = '';
        _dateFrom = _formatDateYmd(start.add(Duration(days: delta * 7)));
        _dateTo = _formatDateYmd(end.add(Duration(days: delta * 7)));
        _page = 1;
      });
      _load(targetPage: 1);
      return;
    }
    if (_activePreset == '1m') {
      final end = DateTime.tryParse(_dateTo) ?? today;
      final nextEnd = _shiftMonthsDate(end, delta);
      final nextStart = _shiftMonthsDate(nextEnd, -1);
      setState(() {
        _selectedMonth = '';
        _dateFrom = _formatDateYmd(nextStart);
        _dateTo = _formatDateYmd(nextEnd);
        _page = 1;
      });
      _load(targetPage: 1);
      return;
    }

    final months = _data?.months ?? const <DocMonthCount>[];
    final fallback =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}';
    final nextMonth = _selectedMonth.isNotEmpty
        ? _shiftMonth(_selectedMonth, delta)
        : (months.isNotEmpty ? months.first.month : fallback);
    setState(() {
      _activePreset = '';
      _selectedMonth = nextMonth;
      _dateFrom = '';
      _dateTo = '';
      _page = 1;
    });
    _load(targetPage: 1);
  }

  Future<void> _openDateFilterSheet() async {
    final months = _data?.months ?? const <DocMonthCount>[];
    final today = _todayKst();
    final todayYmd = _formatDateYmd(today);
    final weekStartYmd = _formatDateYmd(today.subtract(const Duration(days: 6)));
    final monthStartYmd = _formatDateYmd(_shiftMonthsDate(today, -1));
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 500),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                Text(
                  '날짜 · 기간 선택',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  dense: true,
                  title: const Text('전체 기간'),
                  trailing: (_activePreset.isEmpty &&
                          _selectedMonth.isEmpty &&
                          _dateFrom.isEmpty &&
                          _dateTo.isEmpty)
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                  onTap: () => Navigator.of(ctx).pop('__ALL__'),
                ),
                ListTile(
                  dense: true,
                  title: const Text('1일'),
                  subtitle: Text(todayYmd),
                  trailing: _activePreset == '1d'
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                  onTap: () => Navigator.of(ctx).pop('__PRESET_1D__'),
                ),
                ListTile(
                  dense: true,
                  title: const Text('1주일'),
                  subtitle: Text('$weekStartYmd ~ $todayYmd'),
                  trailing: _activePreset == '7d'
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                  onTap: () => Navigator.of(ctx).pop('__PRESET_7D__'),
                ),
                ListTile(
                  dense: true,
                  title: const Text('1달'),
                  subtitle: Text('$monthStartYmd ~ $todayYmd'),
                  trailing: _activePreset == '1m'
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                  onTap: () => Navigator.of(ctx).pop('__PRESET_1M__'),
                ),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.today_rounded, size: 20),
                  title: const Text('특정 날짜 선택 (하루)'),
                  subtitle: (_dateFrom.isNotEmpty && _dateFrom == _dateTo)
                      ? Text(_dateFrom)
                      : null,
                  onTap: () => Navigator.of(ctx).pop('__SINGLE_DAY__'),
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.date_range_rounded, size: 20),
                  title: const Text('기간 선택 (시작 ~ 종료)'),
                  subtitle: (_dateFrom.isNotEmpty || _dateTo.isNotEmpty) &&
                          _dateFrom != _dateTo
                      ? Text(
                          '${_dateFrom.isEmpty ? '...' : _dateFrom} ~ ${_dateTo.isEmpty ? '...' : _dateTo}',
                        )
                      : null,
                  onTap: () => Navigator.of(ctx).pop('__CUSTOM_RANGE__'),
                ),
                if (months.isNotEmpty) const Divider(height: 1),
                for (final m in months)
                  ListTile(
                    dense: true,
                    title: Text(m.month),
                    subtitle: Text('${m.count}개의 글'),
                    trailing: _selectedMonth == m.month
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                    onTap: () => Navigator.of(ctx).pop(m.month),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    if (picked == '__PRESET_1D__') {
      _applyPreset('1d');
      return;
    }
    if (picked == '__PRESET_7D__') {
      _applyPreset('7d');
      return;
    }
    if (picked == '__PRESET_1M__') {
      _applyPreset('1m');
      return;
    }
    if (picked == '__SINGLE_DAY__') {
      final initDay = DateTime.tryParse(_dateFrom) ?? today;
      final selectedDay = await showDatePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime(today.year + 2, 12, 31),
        initialDate: initDay,
        helpText: '조회할 날짜 선택',
        confirmText: '적용',
      );
      if (selectedDay == null || !mounted) return;
      final ymd = _formatDateYmd(selectedDay);
      setState(() {
        _activePreset = '1d';
        _selectedMonth = '';
        _dateFrom = ymd;
        _dateTo = ymd;
        _page = 1;
      });
      _load(targetPage: 1);
      return;
    }
    if (picked == '__CUSTOM_RANGE__') {
      final initStart = DateTime.tryParse(_dateFrom) ??
          today.subtract(const Duration(days: 6));
      final initEnd = DateTime.tryParse(_dateTo) ?? today;
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime(today.year + 2, 12, 31),
        initialDateRange: DateTimeRange(
          start: initStart.isAfter(initEnd) ? initEnd : initStart,
          end: initEnd,
        ),
        helpText: '조회할 날짜 기간 선택',
        saveText: '적용',
      );
      if (range == null || !mounted) return;
      setState(() {
        _activePreset = '';
        _selectedMonth = '';
        _dateFrom = _formatDateYmd(range.start);
        _dateTo = _formatDateYmd(range.end);
        _page = 1;
      });
      _load(targetPage: 1);
      return;
    }
    setState(() {
      _activePreset = '';
      _selectedMonth = picked == '__ALL__' ? '' : picked;
      _dateFrom = '';
      _dateTo = '';
      _page = 1;
    });
    _load(targetPage: 1);
  }

  void _resetFilters() {
    _searchCtrl.clear();
    setState(() {
      _statusFilter = 'all';
      _activePreset = '';
      _selectedMonth = '';
      _dateFrom = '';
      _dateTo = '';
      _page = 1;
    });
    if (widget.selectedCategory != '전체') {
      widget.onCategoryChanged('전체');
    }
    if (widget.selectedTag.isNotEmpty) {
      widget.onClearTag();
    }
    _load(targetPage: 1);
  }

  Future<void> _load({int? targetPage, bool forceRefresh = false}) async {
    if (_loading) return;
    final targetToken = widget.refreshToken;
    final reqPage = targetPage ?? _page;
    setState(() {
      _loading = true;
      _error = null;
      if (targetPage != null) _page = targetPage;
    });
    try {
      final res = await widget.api.getDocPosts(
        category: widget.selectedCategory,
        tag: widget.selectedTag,
        status: _statusFilter,
        query: _searchCtrl.text,
        month: _selectedMonth.isNotEmpty ? _selectedMonth : null,
        dateFrom: _dateFrom.isNotEmpty ? _dateFrom : null,
        dateTo: _dateTo.isNotEmpty ? _dateTo : null,
        sort: 'latest',
        page: reqPage,
        limit: _pageSize,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _data = res;
        _page = res.page;
        _loadedOnce = true;
        _lastLoadedRefreshToken = targetToken;
      });
      widget.onCategoriesUpdated?.call(res.allCategories);
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCategoryManager() async {
    final result = await showDocCategoryManagerSheet(
      context,
      api: widget.api,
    );
    if (result == null || !result.mutated || !mounted) return;
    if (widget.onCategoriesManaged != null) {
      widget.onCategoriesManaged!(result);
    } else {
      final nextCat = result.resolveSelectedCategory(widget.selectedCategory);
      if (nextCat != widget.selectedCategory) {
        widget.onCategoryChanged(nextCat);
      }
      widget.onDataMutated();
      await _load();
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _page = 1);
      _load(targetPage: 1);
    });
  }

  Future<void> _openQuickMemoSheet() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        final theme = Theme.of(ctx);
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '⚡ 빠른 메모 남기기',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: '제목 (비워두면 날짜·시간 자동 저장)',
                    hintText: '예: 오늘 아이디어 메모',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyCtrl,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: '메모 내용',
                    hintText: '기억해 둘 메모나 할 일을 바로 입력해 주세요...',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  icon: const Icon(Icons.bolt_rounded, size: 18),
                  label: const Text('바로 저장'),
                ),
              ],
            ),
          ),
        );
      },
    );

    final rawTitle = titleCtrl.text.trim();
    final rawBody = bodyCtrl.text.trim();
    titleCtrl.dispose();
    bodyCtrl.dispose();

    if (saved != true || !mounted) return;
    if (rawBody.isEmpty && rawTitle.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('메모 내용을 입력해 주세요.')),
      );
      return;
    }

    final now = DateTime.now();
    final autoTitle =
        '빠른 메모 ${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    try {
      await widget.api.createDocPost(
        title: rawTitle.isEmpty ? autoTitle : rawTitle,
        category: '빠른 메모',
        tags: const ['빠른메모'],
        body: rawBody,
        status: 'published',
        visibility: 'private',
      );
      widget.onDataMutated();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('빠른 메모를 저장했습니다.')),
        );
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    }
  }

  void _openReader(DocPostItem post) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DocReaderScreen(
          api: widget.api,
          initialPost: post,
          onEditRequested: widget.onEditPost,
          onDataMutated: () {
            widget.onDataMutated();
            _load();
          },
        ),
      ),
    );
  }

  Future<void> _deletePost(DocPostItem post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('글 삭제'),
        content: Text('"${post.title}" 글을 삭제할까요? 삭제 후 되돌릴 수 없습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.deleteDocPost(post.id);
      if (!mounted) return;
      widget.onDataMutated();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('글을 삭제했습니다.')),
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    }
  }

  Widget _buildPaginationBar(ThemeData theme, ColorScheme cs, DocPostsResponse data) {
    final cur = data.page;
    final total = data.totalPages;
    if (total <= 1) return const SizedBox.shrink();

    final pages = <int>{1, total};
    for (var p = (cur - 1).clamp(1, total); p <= (cur + 1).clamp(1, total); p++) {
      pages.add(p);
    }
    final sortedPages = pages.toList()..sort();

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          OutlinedButton(
            onPressed: cur > 1 && !_loading
                ? () => _load(targetPage: cur - 1)
                : null,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('‹ 이전', style: TextStyle(fontSize: 12.5)),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var idx = 0; idx < sortedPages.length; idx++) ...[
                    if (idx > 0 && sortedPages[idx] - sortedPages[idx - 1] > 1)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '…',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: sortedPages[idx] == cur
                          ? FilledButton(
                              onPressed: null,
                              style: FilledButton.styleFrom(
                                backgroundColor: _docAccent,
                                disabledBackgroundColor: _docAccent,
                                disabledForegroundColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                                minimumSize: const Size(34, 32),
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              child: Text(
                                '${sortedPages[idx]}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          : TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => _load(targetPage: sortedPages[idx]),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                minimumSize: const Size(34, 32),
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              child: Text(
                                '${sortedPages[idx]}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          OutlinedButton(
            onPressed: cur < total && !_loading
                ? () => _load(targetPage: cur + 1)
                : null,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('다음 ›', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final data = _data;
    final items = data?.items ?? const <DocPostItem>[];
    final totalPages = data?.totalPages ?? 1;
    final hasPagination = data != null && totalPages > 1;
    final rawCategories = <String>[
      '전체',
      ...(data?.allCategories ?? kDocDefaultCategories),
      if (widget.selectedCategory.trim().isNotEmpty)
        widget.selectedCategory.trim(),
    ];
    final categories = <String>[];
    final seenCats = <String>{};
    for (final c in rawCategories) {
      final clean = c.trim();
      if (clean.isEmpty || seenCats.contains(clean)) continue;
      seenCats.add(clean);
      categories.add(clean);
    }
    final activeCategoryValue = categories.contains(widget.selectedCategory)
        ? widget.selectedCategory
        : '전체';

    final statusLabel = switch (_statusFilter) {
      'memo' => '빠른 메모',
      'published' => '발행됨',
      'draft' => '임시저장',
      'public' => '외부 공개',
      'private' => '비공개',
      'pinned' => '고정',
      _ => '전체',
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Compact search bar + Quick Memo + New Post icon button
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: _onSearchChanged,
                        onSubmitted: (_) => _load(targetPage: 1),
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: '제목 · 내용 · #태그 검색',
                          hintStyle: const TextStyle(fontSize: 12.5),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 17,
                          ),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 36,
                          ),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 30,
                                    minHeight: 36,
                                  ),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                  ),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _load(targetPage: 1);
                                  },
                                )
                              : null,
                          suffixIconConstraints: const BoxConstraints(
                            minWidth: 30,
                            minHeight: 36,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 0,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 36,
                    child: FilledButton.tonalIcon(
                      onPressed: _openQuickMemoSheet,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.bolt_rounded, size: 16),
                      label: const Text(
                        '메모',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ),
                  if (widget.onNewPost != null) ...[
                    const SizedBox(width: 6),
                    SizedBox(
                      height: 36,
                      child: FilledButton.icon(
                        key: const ValueKey<String>('doc_feed_new_post_btn'),
                        onPressed: widget.onNewPost,
                        style: FilledButton.styleFrom(
                          backgroundColor: _docAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.edit_square, size: 15),
                        label: const Text(
                          '새 글',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 7),
              // Row 2: Period switcher + 2-day quick strip + layout toggle
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '이전 기간',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _stepMonth(-1),
                      icon: const Icon(Icons.chevron_left_rounded, size: 18),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('doc_date_filter_btn'),
                      onPressed: _openDateFilterSheet,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        side: BorderSide(
                          color: (_selectedMonth.isNotEmpty ||
                                  _dateFrom.isNotEmpty ||
                                  _dateTo.isNotEmpty)
                              ? _docAccent
                              : cs.outlineVariant,
                        ),
                      ),
                      icon: Icon(
                        Icons.calendar_month_outlined,
                        size: 14,
                        color: (_selectedMonth.isNotEmpty ||
                                _dateFrom.isNotEmpty ||
                                _dateTo.isNotEmpty)
                            ? _docAccent
                            : cs.onSurfaceVariant,
                      ),
                      label: Text(
                        _dateLabel(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: (_selectedMonth.isNotEmpty ||
                                  _dateFrom.isNotEmpty ||
                                  _dateTo.isNotEmpty)
                              ? _docAccent
                              : null,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '다음 기간',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _stepMonth(1),
                      icon: const Icon(Icons.chevron_right_rounded, size: 18),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final day in _recentDaysKst(count: 2))
                            Builder(
                              builder: (_) {
                                final ymd = _formatDateYmd(day);
                                final isToday =
                                    ymd == _formatDateYmd(_todayKst());
                                final isSelected =
                                    _dateFrom == ymd && _dateTo == ymd;
                                final label = isToday
                                    ? '${day.month}/${day.day} 오늘'
                                    : '${day.month}/${day.day}';
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 1,
                                  ),
                                  child: InkWell(
                                    key: ValueKey<String>(
                                      'doc_quick_day_$ymd',
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => _toggleQuickDay(day),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? _docAccent
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: isSelected
                                              ? Colors.white
                                              : isToday
                                                  ? cs.onSurface
                                                  : cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: Icon(
                        _compactView
                            ? Icons.view_agenda_outlined
                            : Icons.view_list_rounded,
                        size: 15,
                      ),
                      label: Text(
                        _compactView ? '카드' : '목록',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onPressed: () =>
                          setState(() => _compactView = !_compactView),
                    ),
                    if (_hasActiveFilters) ...[
                      const SizedBox(width: 4),
                      TextButton(
                        onPressed: _resetFilters,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 32),
                        ),
                        child: const Text(
                          '초기화',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              // Row 3: Category selection dropdown + Manage button + Status selection dropdown
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: activeCategoryValue != '전체'
                              ? _docAccent
                              : cs.outlineVariant,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          key: const ValueKey<String>(
                            'doc_feed_category_select',
                          ),
                          value: activeCategoryValue,
                          isExpanded: true,
                          isDense: true,
                          icon: const Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 18,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: activeCategoryValue != '전체'
                                ? _docAccent
                                : cs.onSurface,
                          ),
                          items: [
                            for (final cat in categories)
                              DropdownMenuItem<String>(
                                value: cat,
                                child: Text(
                                  cat == '전체' ? '항목: 전체' : cat,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              widget.onCategoryChanged(val);
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 34,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>(
                        'doc_feed_manage_categories_btn',
                      ),
                      onPressed: _openCategoryManager,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 34),
                        side: BorderSide(color: cs.outlineVariant),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: const Text(
                        '수정',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: PopupMenuButton<String>(
                      key: const ValueKey<String>('doc_status_filter_btn'),
                      tooltip: '글 상태 필터',
                      initialValue: _statusFilter,
                      onSelected: (val) {
                        setState(() {
                          _statusFilter = val;
                          _page = 1;
                        });
                        _load(targetPage: 1);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'all', child: Text('전체')),
                        PopupMenuItem(value: 'memo', child: Text('빠른 메모')),
                        PopupMenuItem(value: 'published', child: Text('발행됨')),
                        PopupMenuItem(value: 'draft', child: Text('임시저장')),
                        PopupMenuItem(value: 'public', child: Text('외부 공개')),
                        PopupMenuItem(value: 'private', child: Text('비공개')),
                        PopupMenuItem(value: 'pinned', child: Text('고정')),
                      ],
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: _statusFilter != 'all'
                                ? _docAccent
                                : cs.outlineVariant,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                statusLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: _statusFilter != 'all'
                                      ? _docAccent
                                      : cs.onSurface,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.arrow_drop_down_rounded,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.selectedTag.isNotEmpty) ...[
                const SizedBox(height: 6),
                InputChip(
                  label: Text('태그: #${widget.selectedTag}'),
                  selected: true,
                  visualDensity: VisualDensity.compact,
                  onDeleted: widget.onClearTag,
                ),
              ],
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: StatusBanner(message: _error!, isError: true),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(forceRefresh: true),
            child: _loading && data == null
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? ListView(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 56,
                              horizontal: 20,
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.menu_book_rounded,
                                  size: 42,
                                  color: _docAccent.withValues(alpha: 0.7),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _hasActiveFilters
                                      ? '조건에 맞는 글이 없습니다'
                                      : '표시할 메모나 글이 없습니다',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _hasActiveFilters
                                      ? '날짜나 필터 조건을 초기화해 전체 글을 확인해 보세요.'
                                      : '우측 상단 ⚡ 메모 또는 하단 글쓰기 탭에서 첫 기록을 남겨 보세요.',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                if (_hasActiveFilters) ...[
                                  const SizedBox(height: 12),
                                  OutlinedButton(
                                    onPressed: _resetFilters,
                                    child: const Text('필터 초기화'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                        itemCount: items.length + (hasPagination ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, idx) {
                          if (hasPagination && idx == items.length) {
                            return _buildPaginationBar(theme, cs, data);
                          }
                          final post = items[idx];
                          return _DocPostCard(
                            post: post,
                            compact: _compactView,
                            onTap: () => _openReader(post),
                            onEdit: () => widget.onEditPost(post),
                            onDelete: () => _deletePost(post),
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}

class _DocPostCard extends StatelessWidget {
  const _DocPostCard({
    required this.post,
    required this.compact,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  static const _docAccent = ChoaColors.primary;

  final DocPostItem post;
  final bool compact;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 14,
            vertical: compact ? 10 : 13,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (post.isPinned) ...[
                    const Icon(
                      Icons.push_pin_rounded,
                      size: 16,
                      color: _docAccent,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      post.category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: _docAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (post.isDraft) ...[
                    const SizedBox(width: 6),
                    _MiniBadge(
                      label: '임시',
                      color: const Color(0xFFD97706),
                    ),
                  ],
                  if (post.isPublic) ...[
                    const SizedBox(width: 6),
                    _MiniBadge(
                      label: '공개',
                      color: const Color(0xFF16A34A),
                    ),
                  ],
                  const Spacer(),
                  const SizedBox(width: 6),
                  Text(
                    post.formattedUpdatedAt,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 12,
                      color: cs.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                post.title,
                maxLines: compact ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
              ),
              if (!compact && post.plainSnippet.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  post.plainSnippet,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: !compact && post.tags.isNotEmpty
                        ? Wrap(
                            spacing: 6,
                            runSpacing: 5,
                            children: [
                              for (final tag in post.tags.take(4))
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerHighest
                                        .withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '#$tag',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 12,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                  const SizedBox(width: 6),
                  TextButton.icon(
                    key: ValueKey<String>('doc_feed_edit_${post.id}'),
                    onPressed: onEdit,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: _docAccent,
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text(
                      '수정',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton.icon(
                    key: ValueKey<String>('doc_feed_delete_${post.id}'),
                    onPressed: onDelete,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: const Color(0xFFDC2626),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 15),
                    label: const Text(
                      '삭제',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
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
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

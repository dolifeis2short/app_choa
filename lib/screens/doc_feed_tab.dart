import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/doc_models.dart';
import '../services/choa_api_client.dart';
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
  final ValueChanged<DocPostItem> onEditPost;
  final VoidCallback onDataMutated;
  final ValueChanged<List<String>>? onCategoriesUpdated;
  final ValueChanged<DocCategoryManagerResult>? onCategoriesManaged;

  @override
  State<DocFeedTab> createState() => _DocFeedTabState();
}

class _DocFeedTabState extends State<DocFeedTab> {
  static const _docAccent = Color(0xFF7C3AED);

  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  String _statusFilter = 'all'; // all | published | draft | public
  bool _compactView = false;

  DocPostsResponse? _data;
  bool _loading = false;
  bool _loadedOnce = false;
  int _lastLoadedRefreshToken = -1;
  String? _error;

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
    final filtersChanged = oldWidget.selectedCategory != widget.selectedCategory ||
        oldWidget.selectedTag != widget.selectedTag ||
        oldWidget.refreshToken != widget.refreshToken;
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

  Future<void> _load() async {
    if (_loading) return;
    final targetToken = widget.refreshToken;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getDocPosts(
        category: widget.selectedCategory,
        tag: widget.selectedTag,
        status: _statusFilter,
        query: _searchCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _data = res;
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
    _debounce = Timer(const Duration(milliseconds: 300), _load);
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
        category: '일상 · 메모',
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final data = _data;
    final items = data?.items ?? const <DocPostItem>[];
    final categories = <String>[
      '전체',
      ...(data?.allCategories ?? kDocDefaultCategories),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: _onSearchChanged,
                      onSubmitted: (_) => _load(),
                      decoration: InputDecoration(
                        hintText: '제목 · 내용 · #태그 검색',
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _load();
                                },
                              )
                            : null,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _openQuickMemoSheet,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.bolt_rounded, size: 17),
                    label: const Text('메모'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final entry in const [
                      ('all', '전체'),
                      ('published', '발행됨'),
                      ('draft', '임시저장'),
                      ('public', '외부 공개'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(entry.$2),
                          selected: _statusFilter == entry.$1,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            setState(() => _statusFilter = entry.$1);
                            _load();
                          },
                        ),
                      ),
                    ActionChip(
                      avatar: Icon(
                        _compactView
                            ? Icons.view_agenda_outlined
                            : Icons.view_list_rounded,
                        size: 15,
                      ),
                      label: Text(_compactView ? '카드' : '목록'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          setState(() => _compactView = !_compactView),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final cat in categories)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: Text(cat),
                          selected: widget.selectedCategory == cat,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => widget.onCategoryChanged(cat),
                        ),
                      ),
                    ActionChip(
                      key: const ValueKey<String>(
                        'doc_feed_manage_categories_btn',
                      ),
                      avatar: const Icon(Icons.edit_outlined, size: 15),
                      label: const Text('수정'),
                      visualDensity: VisualDensity.compact,
                      onPressed: _openCategoryManager,
                    ),
                  ],
                ),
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
              if (data != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${items.length}개의 글 (전체 ${data.totalAll})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '탭하여 읽기',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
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
            onRefresh: _load,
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
                                  '표시할 메모나 글이 없습니다',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '우측 상단 ⚡ 메모 또는 하단 글쓰기 탭에서 첫 기록을 남겨 보세요.',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, idx) {
                          final post = items[idx];
                          return _DocPostCard(
                            post: post,
                            compact: _compactView,
                            onTap: () => _openReader(post),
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
  });

  static const _docAccent = Color(0xFF7C3AED);

  final DocPostItem post;
  final bool compact;
  final VoidCallback onTap;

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
              if (!compact && post.tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    for (final tag in post.tags.take(6))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest.withValues(
                            alpha: 0.7,
                          ),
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
                ),
              ],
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

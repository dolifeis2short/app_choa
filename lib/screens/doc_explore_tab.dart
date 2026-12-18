import 'package:material_ui/material_ui.dart';

import '../models/doc_models.dart';
import '../services/choa_api_client.dart';
import '../widgets/common_widgets.dart';

/// Native Doc Tab 2 ("탐색"): Category folder grid with counts and #tag cloud
/// that jumps directly into the filtered feed.
class DocExploreTab extends StatefulWidget {
  const DocExploreTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.refreshToken,
    required this.onSelectCategory,
    required this.onSelectTag,
  });

  final ChoaApiClient api;
  final bool isActive;
  final int refreshToken;
  final ValueChanged<String> onSelectCategory;
  final ValueChanged<String> onSelectTag;

  @override
  State<DocExploreTab> createState() => _DocExploreTabState();
}

class _DocExploreTabState extends State<DocExploreTab> {
  static const _docAccent = Color(0xFF7C3AED);

  DocPostsResponse? _data;
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant DocExploreTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!oldWidget.isActive && widget.isActive && !_loadedOnce) ||
        oldWidget.refreshToken != widget.refreshToken) {
      if (widget.isActive) _load();
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getDocPosts();
      if (!mounted) return;
      setState(() {
        _data = res;
        _loadedOnce = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  IconData _iconForCategory(String category) {
    if (category.contains('투자') || category.contains('주식')) {
      return Icons.candlestick_chart_rounded;
    }
    if (category.contains('개발') || category.contains('인프라')) {
      return Icons.code_rounded;
    }
    if (category.contains('독서') || category.contains('스크랩')) {
      return Icons.auto_stories_rounded;
    }
    return Icons.sticky_note_2_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final data = _data;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          if (_error != null) ...[
            StatusBanner(message: _error!, isError: true),
            const SizedBox(height: 10),
          ],
          if (_loading && data == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 80),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (data != null) ...[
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
                            '카테고리 폴더',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '총 ${data.totalAll}개',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (ctx, constraints) {
                        final itemWidth = (constraints.maxWidth - 10) / 2;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final cat in data.allCategories)
                              SizedBox(
                                width: itemWidth,
                                child: Material(
                                  color: cs.surfaceContainerHighest.withValues(
                                    alpha: 0.45,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => widget.onSelectCategory(cat),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Icon(
                                            _iconForCategory(cat),
                                            size: 18,
                                            color: _docAccent,
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            cat,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${data.categoryCounts[cat] ?? 0}개의 글 ›',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: _docAccent,
                                              fontWeight: FontWeight.w700,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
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
                            '태그 클라우드',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '${data.tagCounts.length}개',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (data.tagCounts.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          '아직 등록된 태그가 없습니다.',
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
                          for (final t in data.tagCounts)
                            ActionChip(
                              label: Text('#${t.tag} (${t.count})'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => widget.onSelectTag(t.tag),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

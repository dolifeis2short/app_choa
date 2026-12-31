import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/doc_models.dart';
import '../services/choa_api_client.dart';
import '../widgets/common_widgets.dart';
import 'doc_reader_screen.dart';

/// Native Doc Tab 4 ("보관함"): Dedicated manager for pinned notes, drafts
/// (1-tap resume editing), and public blog posts (1-tap copy share link).
class DocVaultTab extends StatefulWidget {
  const DocVaultTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.refreshToken,
    required this.onEditPost,
    required this.onDataMutated,
  });

  final ChoaApiClient api;
  final bool isActive;
  final int refreshToken;
  final ValueChanged<DocPostItem> onEditPost;
  final VoidCallback onDataMutated;

  @override
  State<DocVaultTab> createState() => _DocVaultTabState();
}

class _DocVaultTabState extends State<DocVaultTab> {

  String _segment = 'pinned'; // pinned | draft | public
  List<DocPostItem> _allPosts = const [];
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant DocVaultTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!oldWidget.isActive && widget.isActive && !_loadedOnce) ||
        oldWidget.refreshToken != widget.refreshToken) {
      if (widget.isActive) _load();
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getDocPosts(
        summary: true,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _allPosts = res.items;
        _loadedOnce = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _unpin(DocPostItem post) async {
    try {
      await widget.api.updateDocPost(post.id, isPinned: false);
      widget.onDataMutated();
      await _load(forceRefresh: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('상단 고정을 해제했습니다.')),
        );
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    }
  }

  Future<void> _copyLink(DocPostItem post) async {
    await Clipboard.setData(ClipboardData(text: post.publicUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('공개 링크 복사됨: ${post.publicUrl}')),
    );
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
            _load(forceRefresh: true);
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
      await _load(forceRefresh: true);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final pinned = _allPosts.where((p) => p.isPinned).toList();
    final drafts = _allPosts.where((p) => p.isDraft).toList();
    final publics = _allPosts.where((p) => p.isPublic).toList();

    final visible = switch (_segment) {
      'draft' => drafts,
      'public' => publics,
      _ => pinned,
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(fontSize: 13),
              ),
              segments: [
                ButtonSegment(
                  value: 'pinned',
                  label: Text('고정 (${pinned.length})'),
                ),
                ButtonSegment(
                  value: 'draft',
                  label: Text('임시 (${drafts.length})'),
                ),
                ButtonSegment(
                  value: 'public',
                  label: Text('공개 (${publics.length})'),
                ),
              ],
              selected: {_segment},
              onSelectionChanged: (s) => setState(() => _segment = s.first),
            ),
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
            child: _loading && !_loadedOnce
                ? const Center(child: CircularProgressIndicator())
                : visible.isEmpty
                    ? ListView(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 64),
                            child: Center(
                              child: Text(
                                _segment == 'draft'
                                    ? '임시저장된 글이 없습니다.'
                                    : _segment == 'public'
                                        ? '외부 공개된 포스팅이 없습니다.'
                                        : '상단에 고정된 글이 없습니다.',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                        itemCount: visible.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, idx) {
                          final post = visible[idx];
                          return Card(
                            margin: EdgeInsets.zero,
                            child: Padding(
                              padding: const EdgeInsets.all(13),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          post.category,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            color: cs.primary,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        post.formattedUpdatedAt,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          fontSize: 12,
                                          color: cs.onSurfaceVariant,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    post.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton(
                                        onPressed: () => _openReader(post),
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        child: const Text('열기'),
                                      ),
                                      FilledButton.tonalIcon(
                                        onPressed: () =>
                                            widget.onEditPost(post),
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 16,
                                        ),
                                        label: Text(
                                          _segment == 'draft' ? '이어쓰기' : '수정',
                                        ),
                                      ),
                                      if (_segment == 'public')
                                        OutlinedButton.icon(
                                          onPressed: () => _copyLink(post),
                                          style: OutlinedButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                          icon: const Icon(
                                            Icons.link_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('링크 복사'),
                                        )
                                      else if (_segment == 'pinned')
                                        OutlinedButton(
                                          onPressed: () => _unpin(post),
                                          style: OutlinedButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                          child: const Text('고정 해제'),
                                        ),
                                      OutlinedButton.icon(
                                        onPressed: () => _deletePost(post),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFFDC2626),
                                          side: const BorderSide(
                                            color: Color(0xFFDC2626),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('삭제'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}

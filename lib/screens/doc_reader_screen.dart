import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/doc_models.dart';
import '../services/choa_api_client.dart';
import '../widgets/doc_markdown_view.dart';

/// Native full-screen article reader for a single doc.choa.info post.
class DocReaderScreen extends StatefulWidget {
  const DocReaderScreen({
    super.key,
    required this.api,
    required this.initialPost,
    required this.onEditRequested,
    required this.onDataMutated,
  });

  final ChoaApiClient api;
  final DocPostItem initialPost;
  final ValueChanged<DocPostItem> onEditRequested;
  final VoidCallback onDataMutated;

  @override
  State<DocReaderScreen> createState() => _DocReaderScreenState();
}

class _DocReaderScreenState extends State<DocReaderScreen> {
  static const _docAccent = Color(0xFF7C3AED);

  late DocPostItem _post;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _post = widget.initialPost;
  }

  Future<void> _togglePin() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.api.updateDocPost(
        _post.id,
        isPinned: !_post.isPinned,
      );
      if (!mounted) return;
      setState(() => _post = updated);
      widget.onDataMutated();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(updated.isPinned ? '상단에 고정했습니다.' : '상단 고정을 해제했습니다.'),
        ),
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyShareLink() async {
    if (!_post.isPublic) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('비공개 또는 임시저장 글입니다. 수정에서 공개 포스팅으로 발행해 주세요.'),
        ),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: _post.publicUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('공개 링크를 복사했습니다: ${_post.publicUrl}')),
    );
  }

  Future<void> _deletePost() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('글 삭제'),
        content: Text('"${_post.title}" 글을 삭제할까요? 삭제 후 되돌릴 수 없습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await widget.api.deleteDocPost(_post.id);
      if (!mounted) return;
      widget.onDataMutated();
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('글을 삭제했습니다.')),
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(
          _post.category,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            tooltip: _post.isPinned ? '상단 고정 해제' : '상단 고정',
            onPressed: _busy ? null : _togglePin,
            icon: Icon(
              _post.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              color: _post.isPinned ? _docAccent : null,
              size: 20,
            ),
          ),
          IconButton(
            tooltip: '공개 링크 복사',
            onPressed: _copyShareLink,
            icon: const Icon(Icons.link_rounded, size: 20),
          ),
          IconButton(
            tooltip: '수정',
            onPressed: _busy
                ? null
                : () {
                    Navigator.of(context).pop();
                    widget.onEditRequested(_post);
                  },
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
          IconButton(
            tooltip: '삭제',
            onPressed: _busy ? null : _deletePost,
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: Color(0xFFDC2626),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _DocBadge(
                label: _post.category,
                color: _docAccent,
              ),
              _DocBadge(
                label: _post.visibility == 'public' ? '외부 공개' : '비공개',
                color: _post.visibility == 'public'
                    ? const Color(0xFF16A34A)
                    : cs.onSurfaceVariant,
              ),
              if (_post.isDraft)
                const _DocBadge(
                  label: '임시저장',
                  color: Color(0xFFD97706),
                ),
              if (_post.isPinned)
                const _DocBadge(
                  label: '상단 고정',
                  color: _docAccent,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _post.title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '수정 ${_post.formattedUpdatedAt}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: cs.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (_post.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in _post.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '#$t',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
          const SizedBox(height: 14),
          DocMarkdownView(
            markdown: _post.body,
            api: widget.api,
          ),
        ],
      ),
    );
  }
}

class _DocBadge extends StatelessWidget {
  const _DocBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

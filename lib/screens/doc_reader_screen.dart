import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/doc_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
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
  static const _docAccent = ChoaColors.primary;

  late DocPostItem _post;
  bool _busy = false;
  bool _unfurling = false;
  bool _loadingFullPost = false;

  @override
  void initState() {
    super.initState();
    _post = widget.initialPost;
    if (_post.isSummary) {
      _loadFullPost();
    }
  }

  Future<void> _loadFullPost() async {
    setState(() => _loadingFullPost = true);
    try {
      final full = await widget.api.getDocPost(_post.id);
      if (!mounted) return;
      setState(() {
        _post = full;
      });
    } catch (_) {
      // Keep initial summary post visible if offline or single-post fetch fails.
    } finally {
      if (mounted) {
        setState(() => _loadingFullPost = false);
      }
    }
  }

  Future<void> _unfurlAndSavePost(String linkUrl) async {
    if (_unfurling || _busy) return;
    setState(() => _unfurling = true);
    try {
      final result = await widget.api.unfurlDocUrl(linkUrl);
      if (!mounted) return;
      final isGenericTitle = _post.title.trim().isEmpty ||
          RegExp(r'스크랩\s*\(\d{2}\.\d{2}').hasMatch(_post.title) ||
          _post.title.startsWith('http');
      final updated = await widget.api.updateDocPost(
        _post.id,
        title: (isGenericTitle && result.title.isNotEmpty) ? result.title : null,
        body: result.markdown.isNotEmpty ? result.markdown : _post.body,
      );
      if (!mounted) return;
      setState(() => _post = updated);
      widget.onDataMutated();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('링크의 기사 제목과 본문을 불러와 저장했습니다.')),
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('본문 불러오기 실패: ${ex.message}')),
      );
    } finally {
      if (mounted) setState(() => _unfurling = false);
    }
  }

  void _openInAppWebView(String linkUrl) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _DocInAppWebViewScreen(
          title: _post.title,
          url: linkUrl,
        ),
      ),
    );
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
    final externalUrl = extractFirstExternalUrl(_post.body);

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
            onPressed: (_busy || _loadingFullPost)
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
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey<String>('doc_reader_edit_btn'),
                onPressed: (_busy || _loadingFullPost)
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        widget.onEditRequested(_post);
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: _docAccent,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('수정', style: TextStyle(fontSize: 13)),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('doc_reader_delete_btn'),
                onPressed: _busy ? null : _deletePost,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFDC2626),
                  side: const BorderSide(color: Color(0xFFDC2626)),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: const Text('삭제', style: TextStyle(fontSize: 13)),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _togglePin,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: Icon(
                  _post.isPinned
                      ? Icons.push_pin_rounded
                      : Icons.push_pin_outlined,
                  size: 16,
                  color: _post.isPinned ? _docAccent : null,
                ),
                label: Text(
                  _post.isPinned ? '고정 해제' : '상단 고정',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _copyShareLink,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.link_rounded, size: 16),
                label: const Text('링크 복사', style: TextStyle(fontSize: 13)),
              ),
            ],
          ),
          if (externalUrl != null) ...[
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.public_rounded, size: 16, color: cs.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            externalUrl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => _openInAppWebView(externalUrl),
                          icon: const Icon(Icons.article_outlined, size: 16),
                          label: const Text(
                            '웹페이지 바로 보기',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _unfurling
                              ? null
                              : () => _unfurlAndSavePost(externalUrl),
                          icon: _unfurling
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 16),
                          label: Text(
                            _unfurling ? '불러오는 중...' : '본문 가져와 저장',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
          const SizedBox(height: 14),
          if (_loadingFullPost && _post.body.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            DocMarkdownView(
              markdown: _post.body,
              api: widget.api,
            ),
        ],
      ),
    );
  }
}

class _DocInAppWebViewScreen extends StatefulWidget {
  const _DocInAppWebViewScreen({
    required this.title,
    required this.url,
  });

  final String title;
  final String url;

  @override
  State<_DocInAppWebViewScreen> createState() => _DocInAppWebViewScreenState();
}

class _DocInAppWebViewScreenState extends State<_DocInAppWebViewScreen> {
  late final WebViewController _controller;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(
          widget.title.isNotEmpty ? widget.title : widget.url,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        actions: [
          IconButton(
            tooltip: '새로고침',
            onPressed: () => _controller.reload(),
            icon: const Icon(Icons.refresh_rounded, size: 20),
          ),
          IconButton(
            tooltip: '외부 브라우저로 열기',
            onPressed: () async {
              final uri = Uri.tryParse(widget.url);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_progress < 100)
            LinearProgressIndicator(value: _progress / 100.0, minHeight: 2),
          Expanded(child: WebViewWidget(controller: _controller)),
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

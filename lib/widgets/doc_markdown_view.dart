import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/choa_api_client.dart';

/// Lightweight native Flutter Markdown renderer tailored for doc.choa.info posts.
/// Supports headings, bullets, checklists, blockquotes, fenced code blocks,
/// inline formatting, clickable links, and authenticated `/api/doc/images/:id` images.
class DocMarkdownView extends StatelessWidget {
  const DocMarkdownView({
    super.key,
    required this.markdown,
    required this.api,
  });

  final String markdown;
  final ChoaApiClient api;

  static final RegExp _imageOnlyRe = RegExp(r'^!\[([^\]]*)\]\(([^)]+)\)$');
  static final RegExp _inlineRe = RegExp(
    r'(\*\*[^*]+\*\*|\*[^*]+\*|`[^`]+`|\[[^\]]+\]\(https?://[^)]+\))',
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final rawLines = markdown.replaceAll('\r\n', '\n').split('\n');

    final blocks = <Widget>[];
    var inCode = false;
    final codeLines = <String>[];

    void flushCode() {
      if (codeLines.isEmpty) return;
      blocks.add(
        Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              codeLines.join('\n'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                height: 1.45,
              ),
            ),
          ),
        ),
      );
      codeLines.clear();
    }

    for (final raw in rawLines) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('```')) {
        if (!inCode) {
          inCode = true;
          codeLines.clear();
        } else {
          inCode = false;
          flushCode();
        }
        continue;
      }
      if (inCode) {
        codeLines.add(raw);
        continue;
      }
      if (trimmed.isEmpty) {
        blocks.add(const SizedBox(height: 6));
        continue;
      }
      if (trimmed == '---' || trimmed == '***') {
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(
              height: 1,
              color: cs.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
        );
        continue;
      }

      final imgMatch = _imageOnlyRe.firstMatch(trimmed);
      if (imgMatch != null) {
        final alt = imgMatch.group(1) ?? '';
        final url = (imgMatch.group(2) ?? '').trim();
        blocks.add(_buildImageBlock(url, alt, theme, cs));
        continue;
      }

      if (trimmed.startsWith('### ')) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Text(
              trimmed.substring(4),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('## ')) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 5),
            child: Text(
              trimmed.substring(3),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('# ')) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: Text(
              trimmed.substring(2),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('> ')) {
        blocks.add(
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: const Color(0xFF7C3AED).withValues(alpha: 0.08),
              border: const Border(
                left: BorderSide(color: Color(0xFF7C3AED), width: 3),
              ),
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(8),
                bottomRight: Radius.circular(8),
              ),
            ),
            child: _buildRichLine(
              trimmed.substring(2),
              theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.55,
              ),
              cs,
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('- [x] ') ||
          trimmed.startsWith('- [X] ') ||
          trimmed.startsWith('- [ ] ')) {
        final checked = trimmed.startsWith('- [x] ') || trimmed.startsWith('- [X] ');
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 8),
                  child: Icon(
                    checked
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 18,
                    color: checked ? const Color(0xFF7C3AED) : cs.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: _buildRichLine(
                    trimmed.substring(6),
                    theme.textTheme.bodyMedium?.copyWith(
                      height: 1.5,
                      decoration: checked ? TextDecoration.lineThrough : null,
                      color: checked ? cs.onSurfaceVariant : null,
                    ),
                    cs,
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7, right: 8, left: 4),
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: cs.onSurfaceVariant,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: _buildRichLine(
                    trimmed.substring(2),
                    theme.textTheme.bodyMedium?.copyWith(height: 1.55),
                    cs,
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }

      blocks.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: _buildRichLine(
            trimmed,
            theme.textTheme.bodyMedium?.copyWith(height: 1.6),
            cs,
          ),
        ),
      );
    }

    if (inCode) {
      flushCode();
    }

    if (blocks.isEmpty) {
      return Text(
        '작성된 본문이 없습니다.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: cs.onSurfaceVariant,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }

  Widget _buildImageBlock(
    String rawUrl,
    String alt,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final resolvedUrl = rawUrl.startsWith('/api/doc/images/')
        ? '${api.docBaseUrl}$rawUrl'
        : (rawUrl.startsWith('http://') || rawUrl.startsWith('https://'))
            ? rawUrl
            : null;
    if (resolvedUrl == null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.5),
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Image.network(
            resolvedUrl,
            headers: rawUrl.startsWith('/api/doc/images/')
                ? api.imageAuthHeaders
                : null,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    Icons.broken_image_outlined,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      alt.isEmpty ? '이미지를 불러올 수 없습니다.' : alt,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRichLine(String text, TextStyle? baseStyle, ColorScheme cs) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final m in _inlineRe.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final token = m.group(0)!;
      if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        );
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      } else if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                token.substring(1, token.length - 1),
                style: baseStyle?.copyWith(
                  fontFamily: 'monospace',
                  fontSize: (baseStyle.fontSize ?? 14) - 1.5,
                ),
              ),
            ),
          ),
        );
      } else if (token.startsWith('[')) {
        final splitIdx = token.indexOf('](');
        if (splitIdx > 0) {
          final label = token.substring(1, splitIdx);
          final href = token.substring(splitIdx + 2, token.length - 1);
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: InkWell(
                onTap: () async {
                  final uri = Uri.tryParse(href);
                  if (uri != null) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                child: Text(
                  label,
                  style: baseStyle?.copyWith(
                    color: const Color(0xFF7C3AED),
                    decoration: TextDecoration.underline,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        } else {
          spans.add(TextSpan(text: token));
        }
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
    );
  }
}

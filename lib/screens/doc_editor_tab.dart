import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/doc_models.dart';
import '../services/choa_api_client.dart';
import '../services/doc_share_bridge.dart';
import '../widgets/doc_category_manager_sheet.dart';
import '../widgets/doc_markdown_view.dart';

/// Native Doc Tab 3 ("글쓰기"): Markdown post & memo editor with live preview,
/// formatting toolbar, Korean voice dictation, gallery image upload, and Android Share Sheet import.
class DocEditorTab extends StatefulWidget {
  const DocEditorTab({
    super.key,
    required this.api,
    required this.editingPost,
    required this.onSaved,
    required this.onCancelEdit,
    this.incomingShare,
    this.onShareConsumed,
    this.availableCategories = kDocDefaultCategories,
    this.onCategoriesManaged,
  });

  final ChoaApiClient api;
  final DocPostItem? editingPost;
  final VoidCallback onSaved;
  final VoidCallback onCancelEdit;
  final SharedDocDraft? incomingShare;
  final VoidCallback? onShareConsumed;
  final List<String> availableCategories;
  final ValueChanged<DocCategoryManagerResult>? onCategoriesManaged;

  @override
  State<DocEditorTab> createState() => _DocEditorTabState();
}

class _DocEditorTabState extends State<DocEditorTab> {
  static const MethodChannel _speechChannel = MethodChannel('choa.info/speech');

  final _titleCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();

  String _selectedCategory = kDocUncategorized;
  String _visibility = 'private'; // private | public
  bool _isPinned = false;
  bool _previewMode = false;
  bool _saving = false;
  bool _uploadingImage = false;
  bool _listeningSpeech = false;
  bool _unfurlingUrl = false;
  int? _loadedEditId;
  int? _lastShareTimestamp;

  @override
  void initState() {
    super.initState();
    _syncEditingPost(widget.editingPost);
    if (widget.incomingShare != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.incomingShare != null) {
          _applyIncomingShare(widget.incomingShare!);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant DocEditorTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editingPost?.id != widget.editingPost?.id ||
        oldWidget.editingPost?.updatedAt != widget.editingPost?.updatedAt ||
        oldWidget.editingPost?.title != widget.editingPost?.title ||
        oldWidget.editingPost?.body != widget.editingPost?.body) {
      _syncEditingPost(widget.editingPost);
    }
    final nextShare = widget.incomingShare;
    if (nextShare != null && nextShare.receivedAtMs != _lastShareTimestamp) {
      _applyIncomingShare(nextShare);
    }
  }

  Future<void> _applyIncomingShare(SharedDocDraft draft) async {
    _lastShareTimestamp = draft.receivedAtMs;
    _loadedEditId = null;
    _titleCtrl.text = draft.title;
    final sharedCat = draft.category.trim();
    _tagsCtrl.text = draft.tags.join(', ');
    _bodyCtrl.text = draft.body;
    setState(() {
      _selectedCategory = sharedCat.isEmpty ? kDocUncategorized : sharedCat;
      _visibility = 'private';
      _isPinned = false;
      _previewMode = false;
    });
    widget.onShareConsumed?.call();

    if (draft.hasImage) {
      await _uploadSharedImage(
        filename: draft.imageFilename!,
        mimeType: draft.imageMimeType ?? _mimeFromFilename(draft.imageFilename!),
        dataBase64: draft.imageBase64!,
      );
    } else if (draft.primaryUrl != null && draft.primaryUrl!.isNotEmpty) {
      await _unfurlUrlIntoEditor(
        draft.primaryUrl!,
        replaceExistingBody: true,
        replaceGenericTitle: true,
      );
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('공유된 내용을 Doc 편집기에 불러왔습니다.')),
      );
    }
  }

  Future<void> _unfurlUrlIntoEditor(
    String url, {
    bool replaceExistingBody = false,
    bool replaceGenericTitle = false,
  }) async {
    if (_unfurlingUrl) return;
    setState(() => _unfurlingUrl = true);
    try {
      final result = await widget.api.unfurlDocUrl(url);
      if (!mounted) return;
      final curTitle = _titleCtrl.text.trim();
      final isGenericTitle = curTitle.isEmpty ||
          RegExp(r'스크랩\s*\(\d{2}\.\d{2}').hasMatch(curTitle) ||
          curTitle.startsWith('http');
      if (result.title.isNotEmpty && (curTitle.isEmpty || (replaceGenericTitle && isGenericTitle))) {
        _titleCtrl.text = result.title;
      }
      if ((_selectedCategory.trim().isEmpty ||
              _selectedCategory.trim() == kDocUncategorized) &&
          result.suggestedCategory.isNotEmpty) {
        _selectedCategory = result.suggestedCategory.trim();
      }
      if (result.suggestedTags.isNotEmpty) {
        final mergedTags = <String>{
          ..._parseTags(),
          ...result.suggestedTags,
        };
        _tagsCtrl.text = mergedTags.join(', ');
      }
      if (result.markdown.isNotEmpty) {
        if (replaceExistingBody || _bodyCtrl.text.trim().isEmpty) {
          _bodyCtrl.text = result.markdown;
        } else {
          _insertMarkdown('\n\n${result.markdown}\n');
        }
      }
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.content.isNotEmpty
                ? '링크에서 기사 제목과 본문을 불러왔습니다.'
                : '링크의 제목과 요약 정보를 불러왔습니다.',
          ),
        ),
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('링크 본문 불러오기 실패 (링크는 유지됨): ${ex.message}')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('링크 본문을 가져오지 못해 원본 링크만 유지했습니다.')),
      );
    } finally {
      if (mounted) setState(() => _unfurlingUrl = false);
    }
  }

  Future<void> _promptAndUnfurlUrl() async {
    if (_unfurlingUrl) return;
    final existingUrl = extractFirstExternalUrl(_bodyCtrl.text) ?? '';
    final urlCtrl = TextEditingController(text: existingUrl);
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('링크에서 본문 가져오기'),
        content: TextField(
          controller: urlCtrl,
          autofocus: existingUrl.isEmpty,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://...',
            labelText: '기사 · 블로그 · 유튜브 URL',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(urlCtrl.text.trim()),
            child: const Text('불러오기'),
          ),
        ],
      ),
    );
    urlCtrl.dispose();
    if (chosen != null && chosen.isNotEmpty && mounted) {
      final isOnlyLink = _bodyCtrl.text.trim().length < 200 && existingUrl == chosen;
      await _unfurlUrlIntoEditor(
        chosen,
        replaceExistingBody: isOnlyLink,
        replaceGenericTitle: true,
      );
    }
  }

  Future<void> _uploadSharedImage({
    required String filename,
    required String mimeType,
    required String dataBase64,
  }) async {
    if (_uploadingImage) return;
    setState(() => _uploadingImage = true);
    try {
      final uploaded = await widget.api.uploadDocImage(
        filename: filename,
        mimeType: mimeType,
        dataBase64: dataBase64,
        isPublic: _visibility == 'public',
      );
      if (!mounted) return;
      final prefix = _bodyCtrl.text.trim().isEmpty ? '' : '\n\n';
      _insertMarkdown('$prefix${uploaded.markdown}\n');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('공유 이미지를 Doc에 첨부했습니다 ($filename)')),
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('공유 이미지 업로드 실패: ${ex.message}')),
      );
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _startVoiceInput() async {
    if (_listeningSpeech) return;
    setState(() => _listeningSpeech = true);
    try {
      final spoken = await _speechChannel.invokeMethod<String>('listen', {
        'locale': 'ko-KR',
        'prompt': 'Doc 메모 내용을 말씀해 주세요...',
      });
      if (!mounted) return;
      final trimmed = (spoken ?? '').trim();
      if (trimmed.isNotEmpty) {
        final text = _bodyCtrl.text;
        final sel = _bodyCtrl.selection;
        final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
        final needsSpace = start > 0 &&
            !RegExp(r'[\s\n]$').hasMatch(text.substring(0, start));
        _insertMarkdown('${needsSpace ? ' ' : ''}$trimmed');
      }
    } on PlatformException catch (ex) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ex.message ?? '음성 인식을 사용할 수 없습니다.'),
        ),
      );
    } on MissingPluginException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('이 기기에서는 음성 입력을 지원하지 않습니다.')),
      );
    } finally {
      if (mounted) setState(() => _listeningSpeech = false);
    }
  }

  void _syncEditingPost(DocPostItem? post) {
    if (post == null) {
      if (_loadedEditId != null) {
        _resetForm();
      }
      return;
    }
    _loadedEditId = post.id;
    _titleCtrl.text = post.title;
    final postCat = post.category.trim();
    _selectedCategory = postCat.isEmpty ? kDocUncategorized : postCat;
    _tagsCtrl.text = post.tags.join(', ');
    _bodyCtrl.text = post.body;
    _visibility = post.visibility == 'public' ? 'public' : 'private';
    _isPinned = post.isPinned;
    _previewMode = false;
    if (post.isSummary) {
      _loadFullPostForEdit(post.id);
    }
  }

  Future<void> _loadFullPostForEdit(int postId) async {
    try {
      final full = await widget.api.getDocPost(postId);
      if (!mounted || _loadedEditId != postId) return;
      _titleCtrl.text = full.title;
      final postCat = full.category.trim();
      _tagsCtrl.text = full.tags.join(', ');
      _bodyCtrl.text = full.body;
      setState(() {
        _selectedCategory = postCat.isEmpty ? kDocUncategorized : postCat;
        _visibility = full.visibility == 'public' ? 'public' : 'private';
        _isPinned = full.isPinned;
      });
    } catch (_) {
      // Keep summary fields if single-post fetch fails.
    }
  }

  void _resetForm() {
    _loadedEditId = null;
    _titleCtrl.clear();
    _tagsCtrl.clear();
    _bodyCtrl.clear();
    setState(() {
      _selectedCategory = kDocUncategorized;
      _visibility = 'private';
      _isPinned = false;
      _previewMode = false;
    });
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _tagsCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  void _insertMarkdown(String snippet) {
    final text = _bodyCtrl.text;
    final sel = _bodyCtrl.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final updated = text.replaceRange(start, end, snippet);
    _bodyCtrl.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    if (_previewMode) {
      setState(() => _previewMode = false);
    }
  }

  String _mimeFromFilename(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/png';
  }

  Future<void> _pickAndUploadImage() async {
    if (_uploadingImage) return;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif'],
      );
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      if (bytes.length > 8 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('이미지는 최대 8MB까지 업로드할 수 있습니다.')),
          );
        }
        return;
      }

      setState(() => _uploadingImage = true);
      final uploaded = await widget.api.uploadDocImage(
        filename: file.name,
        mimeType: _mimeFromFilename(file.name),
        dataBase64: base64Encode(bytes),
        isPublic: _visibility == 'public',
      );
      if (!mounted) return;
      _insertMarkdown('\n${uploaded.markdown}\n');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('이미지 첨부 완료 (${file.name})')),
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('이미지를 선택하거나 읽는 중 오류가 발생했습니다.')),
      );
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  List<String> _parseTags() {
    return _tagsCtrl.text
        .split(',')
        .map((e) => e.trim().replaceFirst(RegExp(r'^#+'), ''))
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
  }

  Future<void> _save({required String status}) async {
    if (_saving) return;
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text;
    if (title.isEmpty && body.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('제목이나 본문 내용을 입력해 주세요.')),
      );
      return;
    }

    final effectiveTitle = title.isEmpty ? '제목 없는 메모' : title;
    final category = _selectedCategory.trim().isEmpty
        ? kDocUncategorized
        : _selectedCategory.trim();
    final tags = _parseTags();

    setState(() => _saving = true);
    try {
      final editTarget = widget.editingPost;
      if (editTarget != null) {
        await widget.api.updateDocPost(
          editTarget.id,
          title: effectiveTitle,
          category: category,
          tags: tags,
          body: body,
          status: status,
          visibility: _visibility,
          isPinned: _isPinned,
        );
      } else {
        await widget.api.createDocPost(
          title: effectiveTitle,
          category: category,
          tags: tags,
          body: body,
          status: status,
          visibility: _visibility,
          isPinned: _isPinned,
        );
      }
      if (!mounted) return;
      _resetForm();
      widget.onSaved();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'draft'
                ? '임시저장했습니다.'
                : (editTarget != null ? '글을 수정했습니다.' : '글을 발행했습니다.'),
          ),
        ),
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openCategoryManager() async {
    final result = await showDocCategoryManagerSheet(
      context,
      api: widget.api,
    );
    if (result == null || !result.mutated || !mounted) return;
    final cur = _selectedCategory.trim();
    if (cur.isNotEmpty) {
      final remapped = result.renamedMap[cur];
      if (remapped != null && remapped.isNotEmpty) {
        _selectedCategory = result.deletedNames.contains(remapped)
            ? kDocUncategorized
            : remapped;
      } else if (result.deletedNames.contains(cur)) {
        _selectedCategory = kDocUncategorized;
      }
    }
    setState(() {});
    widget.onCategoriesManaged?.call(result);
  }

  List<String> _selectableCategories(String currentCategory) {
    final base = widget.availableCategories.isNotEmpty
        ? widget.availableCategories
        : kDocDefaultCategories;
    final ordered = <String>[];
    final seen = <String>{};
    void addIfValid(String raw) {
      final clean = raw.trim();
      if (clean.isEmpty ||
          clean == '전체' ||
          clean == kDocUncategorized ||
          seen.contains(clean)) {
        return;
      }
      seen.add(clean);
      ordered.add(clean);
    }

    for (final cat in base) {
      addIfValid(cat);
    }
    addIfValid(currentCategory);
    ordered.add(kDocUncategorized);
    return ordered;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isEditing = widget.editingPost != null;
    final effectiveCategory = _selectedCategory.trim().isEmpty
        ? kDocUncategorized
        : _selectedCategory.trim();
    final selectableCategories = _selectableCategories(effectiveCategory);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isEditing ? '글 수정' : '새 글 작성',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (isEditing)
              TextButton(
                onPressed: () {
                  _resetForm();
                  widget.onCancelEdit();
                },
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('새 글로'),
              ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(fontSize: 13.5),
              ),
              segments: const [
                ButtonSegment(value: false, label: Text('작성')),
                ButtonSegment(value: true, label: Text('미리보기')),
              ],
              selected: {_previewMode},
              onSelectionChanged: (s) =>
                  setState(() => _previewMode = s.first),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(
            labelText: '제목',
            hintText: '제목을 입력하세요...',
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final cat in selectableCategories)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(cat),
                    selected: effectiveCategory == cat,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) =>
                        setState(() => _selectedCategory = cat),
                  ),
                ),
              ActionChip(
                key: const ValueKey<String>(
                  'doc_editor_manage_categories_btn',
                ),
                avatar: const Icon(Icons.edit_outlined, size: 15),
                label: const Text('수정'),
                visualDensity: VisualDensity.compact,
                onPressed: _openCategoryManager,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey<String>(
                  'doc_editor_category_${effectiveCategory}_${selectableCategories.join("|")}',
                ),
                initialValue: effectiveCategory,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '카테고리',
                  isDense: true,
                ),
                items: [
                  for (final cat in selectableCategories)
                    DropdownMenuItem<String>(
                      value: cat,
                      child: Text(
                        cat,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _selectedCategory = v);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey<String>('doc_editor_visibility_$_visibility'),
                initialValue: _visibility,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '공개 범위',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'private', child: Text('🔒 나만 보기')),
                  DropdownMenuItem(value: 'public', child: Text('🌐 공개 포스팅')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _visibility = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _tagsCtrl,
          decoration: const InputDecoration(
            labelText: '태그 (쉼표 구분)',
            hintText: '예: 미국주식, 메모, 전략',
            isDense: true,
          ),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('목록 상단에 고정'),
          value: _isPinned,
          onChanged: (v) => setState(() => _isPinned = v),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final item in const [
                      ('H2', '\n## 소제목\n'),
                      ('B', '**강조**'),
                      ('• 목록', '\n- 항목'),
                      ('☑ 체크', '\n- [ ] 할 일'),
                      ('❝ 인용', '\n> 인용구'),
                      ('</> 코드', '\n```text\n코드\n```\n'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          label: Text(item.$1),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _insertMarkdown(item.$2),
                        ),
                      ),
                    ActionChip(
                      avatar: _uploadingImage
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.image_outlined, size: 16),
                      label: Text(_uploadingImage ? '업로드 중...' : '사진 첨부'),
                      visualDensity: VisualDensity.compact,
                      onPressed: _uploadingImage ? null : _pickAndUploadImage,
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: _unfurlingUrl
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.link_rounded, size: 16),
                      label: Text(_unfurlingUrl ? '불러오는 중...' : '링크 본문'),
                      visualDensity: VisualDensity.compact,
                      onPressed: _unfurlingUrl ? null : _promptAndUnfurlUrl,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filledTonal(
              tooltip: '음성 입력',
              onPressed: _listeningSpeech ? null : _startVoiceInput,
              style: IconButton.styleFrom(
                visualDensity: VisualDensity.compact,
                backgroundColor: _listeningSpeech
                    ? const Color(0xFFEF4444).withValues(alpha: 0.16)
                    : null,
              ),
              icon: _listeningSpeech
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.mic_none_rounded,
                      size: 20,
                      color: cs.primary,
                    ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_previewMode)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 200),
                child: DocMarkdownView(
                  markdown: _bodyCtrl.text,
                  api: widget.api,
                ),
              ),
            ),
          )
        else
          TextField(
            controller: _bodyCtrl,
            minLines: 10,
            maxLines: 18,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(
              hintText: '마크다운으로 자유롭게 작성하세요...\n(우측 마이크 아이콘으로 음성 입력 · 사진 첨부 가능)',
              alignLabelWithHint: true,
              filled: true,
              fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.25),
            ),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => _save(status: 'draft'),
                child: const Text('임시저장'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: _saving ? null : () => _save(status: 'published'),
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(isEditing ? '수정 저장' : '발행하기'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';

/// Pure Gemini AI Agent chat screen shown on the choa.info Home tab.
class HomeTab extends StatefulWidget {
  const HomeTab({
    super.key,
    required this.api,
    required this.isActive,
  });

  final ChoaApiClient api;
  final bool isActive;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  static const String _prefModelKey = 'choa_agent_model';
  static const String _prefSearchKey = 'choa_agent_web_search';
  static const String _prefPromptKey = 'choa_agent_system_prompt';

  static const int _maxFiles = 5;
  static const int _maxFileBytes = 10 * 1024 * 1024;
  static const int _maxTotalBytes = 15 * 1024 * 1024;

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<AgentChatMessage> _messages = [];
  final List<AgentAttachmentData> _pendingAttachments = [];
  List<AgentModelOption> _models = const [
    AgentModelOption(id: 'gemini-3.5-flash-lite', label: 'Gemini 3.5 Flash-Lite'),
  ];
  String _defaultModel = 'gemini-3.5-flash-lite';
  String _selectedModel = 'gemini-3.5-flash-lite';
  bool _webSearchEnabled = true;
  String _customSystemPrompt = '';
  bool _configured = true;
  bool _statusLoaded = false;
  bool _streaming = false;
  StreamSubscription<AgentStreamEvent>? _streamSub;

  @override
  void initState() {
    super.initState();
    _loadSavedPrefs();
    if (widget.isActive) {
      _loadStatus();
    }
  }

  @override
  void didUpdateWidget(covariant HomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_statusLoaded) {
      _loadStatus();
    }
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final savedModel = prefs.getString(_prefModelKey);
      final savedSearch = prefs.getBool(_prefSearchKey);
      final savedPrompt = prefs.getString(_prefPromptKey);
      setState(() {
        if (savedModel != null && savedModel.isNotEmpty) {
          _selectedModel = savedModel;
        }
        if (savedSearch != null) {
          _webSearchEnabled = savedSearch;
        }
        if (savedPrompt != null) {
          _customSystemPrompt = savedPrompt;
        }
      });
    } catch (_) {
      // ignore in tests
    }
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefModelKey, _selectedModel);
      await prefs.setBool(_prefSearchKey, _webSearchEnabled);
      if (_customSystemPrompt.trim().isEmpty) {
        await prefs.remove(_prefPromptKey);
      } else {
        await prefs.setString(_prefPromptKey, _customSystemPrompt.trim());
      }
    } catch (_) {
      // ignore
    }
  }

  Future<void> _loadStatus() async {
    try {
      final status = await widget.api.getAgentStatus();
      if (!mounted) return;
      setState(() {
        _statusLoaded = true;
        _configured = status.configured;
        _defaultModel = status.defaultModel;
        if (status.models.isNotEmpty) {
          _models = status.models;
        }
        final hasCurrent = _models.any((m) => m.id == _selectedModel);
        if (!hasCurrent) {
          _selectedModel = status.defaultModel;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _statusLoaded = true);
      }
    }
  }

  String _activeModelLabel() {
    for (final m in _models) {
      if (m.id == _selectedModel) return m.label;
    }
    return _models.isNotEmpty ? _models.first.label : _selectedModel;
  }

  static String _inferMimeType(String fileName, {bool preferImage = false}) {
    final dot = fileName.lastIndexOf('.');
    final ext = dot >= 0 ? fileName.substring(dot + 1).toLowerCase() : '';
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'heic':
        return 'image/heic';
      case 'pdf':
        return 'application/pdf';
      case 'csv':
        return 'text/csv';
      case 'md':
      case 'markdown':
        return 'text/markdown';
      case 'txt':
      case 'log':
      case 'sql':
      case 'py':
      case 'java':
      case 'kt':
      case 'dart':
      case 'js':
      case 'ts':
      case 'yaml':
      case 'yml':
        return 'text/plain';
      case 'json':
        return 'application/json';
      case 'xml':
        return 'application/xml';
      case 'html':
      case 'htm':
        return 'text/html';
      case 'mp3':
        return 'audio/mpeg';
      case 'wav':
        return 'audio/wav';
      case 'm4a':
        return 'audio/mp4';
      case 'mp4':
        return 'video/mp4';
      default:
        return preferImage ? 'image/jpeg' : 'application/octet-stream';
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _openAttachSheet() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: cs.outlineVariant,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Text(
                  '파일 및 이미지 첨부',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  leading: Icon(Icons.image_outlined, color: cs.primary),
                  title: const Text(
                    '이미지 업로드',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text('사진, 스크린샷, 차트 이미지'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onTap: () => Navigator.of(ctx).pop('image'),
                ),
                ListTile(
                  leading: Icon(Icons.description_outlined, color: cs.primary),
                  title: const Text(
                    '파일 업로드 (PDF · 문서 · CSV)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text('PDF, CSV, TXT, Markdown, 코드 파일'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onTap: () => Navigator.of(ctx).pop('file'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (action == null || !mounted) return;
    await _pickAttachments(isImage: action == 'image');
  }

  Future<void> _pickAttachments({required bool isImage}) async {
    try {
      final picked = await FilePicker.pickFiles(
        type: isImage ? FileType.image : FileType.any,
      );
      if (picked.isEmpty || !mounted) return;

      var totalBytes = _pendingAttachments.fold<int>(
        0,
        (acc, a) => acc + a.sizeBytes,
      );

      for (final file in picked) {
        if (_pendingAttachments.length >= _maxFiles) {
          _showSnack('파일은 한 번에 최대 $_maxFiles개까지 첨부할 수 있습니다.');
          break;
        }
        final bytes = await file.readAsBytes();
        if (bytes.length > _maxFileBytes) {
          _showSnack('${file.name}: 파일당 최대 10MB까지 첨부할 수 있습니다.');
          continue;
        }
        if (totalBytes + bytes.length > _maxTotalBytes) {
          _showSnack('첨부 파일 총 용량은 최대 15MB까지 가능합니다.');
          break;
        }
        final mime = _inferMimeType(file.name, preferImage: isImage);
        final att = AgentAttachmentData(
          name: file.name,
          mimeType: mime,
          base64Data: base64Encode(bytes),
          sizeBytes: bytes.length,
          previewBytes: mime.startsWith('image/') ? bytes : null,
        );
        totalBytes += bytes.length;
        if (mounted) {
          setState(() => _pendingAttachments.add(att));
        }
      }
    } catch (_) {
      _showSnack('파일을 불러오지 못했습니다.');
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  void _stopStreaming() {
    _streamSub?.cancel();
    _streamSub = null;
    if (!mounted) return;
    setState(() {
      _streaming = false;
      if (_messages.isNotEmpty &&
          !_messages.last.isUser &&
          _messages.last.text.trim().isEmpty) {
        _messages.removeLast();
      }
    });
  }

  void _startNewChat() {
    _streamSub?.cancel();
    _streamSub = null;
    setState(() {
      _streaming = false;
      _messages.clear();
      _pendingAttachments.clear();
    });
  }

  Future<void> _openAgentSettings() async {
    final result = await showModalBottomSheet<_AgentSettingsResult>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _AgentSettingsSheet(
        models: _models,
        defaultModel: _defaultModel,
        initialModel: _selectedModel,
        initialWebSearch: _webSearchEnabled,
        initialSystemPrompt: _customSystemPrompt,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _selectedModel = result.model;
      _webSearchEnabled = result.webSearch;
      _customSystemPrompt = result.systemPrompt;
    });
    await _savePrefs();
  }

  void _sendMessage() {
    if (_streaming) {
      _stopStreaming();
      return;
    }

    final text = _inputController.text.trim();
    if (text.isEmpty && _pendingAttachments.isEmpty) return;

    final currentAttachments = List<AgentAttachmentData>.from(
      _pendingAttachments,
    );
    _inputController.clear();
    _pendingAttachments.clear();

    final history = _messages
        .where((m) => !m.isError && m.text.trim().isNotEmpty)
        .map((m) => AgentChatMessage(role: m.role, text: m.text))
        .toList();
    history.add(
      AgentChatMessage(
        role: 'user',
        text: text,
        attachments: currentAttachments,
      ),
    );

    setState(() {
      _messages.add(
        AgentChatMessage(
          role: 'user',
          text: text,
          attachments: currentAttachments,
        ),
      );
      _messages.add(const AgentChatMessage(role: 'model', text: ''));
      _streaming = true;
    });
    _scrollToBottom();

    final replyIndex = _messages.length - 1;

    _streamSub?.cancel();
    _streamSub = widget.api
        .streamAgentChat(
          messages: history,
          model: _selectedModel,
          webSearch: _webSearchEnabled,
          systemPrompt: _customSystemPrompt,
        )
        .listen(
      (event) {
        if (!mounted || replyIndex >= _messages.length) return;
        switch (event.type) {
          case AgentStreamEventType.delta:
            final chunk = event.text ?? '';
            if (chunk.isEmpty) return;
            setState(() {
              final cur = _messages[replyIndex];
              _messages[replyIndex] = cur.copyWith(text: cur.text + chunk);
            });
            _scrollToBottom();
            break;
          case AgentStreamEventType.sources:
            final list = event.sources ?? const [];
            if (list.isEmpty) return;
            setState(() {
              final cur = _messages[replyIndex];
              _messages[replyIndex] = cur.copyWith(sources: list);
            });
            _scrollToBottom();
            break;
          case AgentStreamEventType.error:
            final msg = event.message ?? 'AI 응답 오류가 발생했습니다.';
            setState(() {
              final cur = _messages[replyIndex];
              final nextText =
                  cur.text.isEmpty ? msg : '${cur.text}\n\n오류: $msg';
              _messages[replyIndex] = cur.copyWith(
                text: nextText,
                isError: true,
              );
              _streaming = false;
            });
            _scrollToBottom();
            break;
          case AgentStreamEventType.done:
            setState(() => _streaming = false);
            break;
        }
      },
      onError: (_) {
        if (!mounted || replyIndex >= _messages.length) return;
        setState(() {
          final cur = _messages[replyIndex];
          _messages[replyIndex] = cur.copyWith(
            text: cur.text.isEmpty
                ? '네트워크 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.'
                : cur.text,
            isError: cur.text.isEmpty,
          );
          _streaming = false;
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() => _streaming = false);
      },
    );
  }

  Future<void> _copyMessage(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    _showSnack('답변을 복사했습니다.');
  }

  Future<void> _openSourceUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // ignore
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _streaming ? null : _openAgentSettings,
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 15,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _activeModelLabel(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: cs.onSurface,
                              ),
                            ),
                          ),
                          if (_webSearchEnabled) ...[
                            const SizedBox(width: 4),
                            Icon(
                              Icons.public_rounded,
                              size: 14,
                              color: cs.primary,
                            ),
                          ],
                          const SizedBox(width: 2),
                          Icon(
                            Icons.tune_rounded,
                            size: 15,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'AI 모델 설정',
                visualDensity: VisualDensity.compact,
                onPressed: _streaming ? null : _openAgentSettings,
                icon: const Icon(Icons.settings_outlined, size: 19),
              ),
              TextButton.icon(
                onPressed:
                    _messages.isEmpty && _pendingAttachments.isEmpty && !_streaming
                        ? null
                        : _startNewChat,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text(
                  '새 대화',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        if (_statusLoaded && !_configured)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Gemini API 키가 아직 서버에 설정되지 않았습니다. 키 등록 후 바로 대화할 수 있습니다.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        Expanded(
          child: _messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: cs.primary,
                            size: 26,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '무엇을 도와드릴까요?',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                  itemCount: _messages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final msg = _messages[index];
                    final isTyping =
                        _streaming && !msg.isUser && index == _messages.length - 1;
                    return _ChatBubble(
                      message: msg,
                      isTyping: isTyping,
                      onOpenSource: _openSourceUrl,
                      onCopy: msg.isUser || msg.text.isEmpty || isTyping
                          ? null
                          : () => _copyMessage(msg.text),
                    );
                  },
                ),
        ),
        if (_pendingAttachments.isNotEmpty)
          SizedBox(
            height: 58,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              itemCount: _pendingAttachments.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final att = _pendingAttachments[idx];
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (att.previewBytes != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(
                            Uint8List.fromList(att.previewBytes!),
                            width: 34,
                            height: 34,
                            fit: BoxFit.cover,
                          ),
                        )
                      else
                        Icon(
                          Icons.description_outlined,
                          size: 20,
                          color: cs.primary,
                        ),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              att.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              _formatBytes(att.sizeBytes),
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 2),
                      InkWell(
                        onTap: () => setState(() {
                          _pendingAttachments.removeAt(idx);
                        }),
                        borderRadius: BorderRadius.circular(999),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(Icons.close_rounded, size: 15),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Container(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    onPressed: _streaming ? null : _openAttachSheet,
                    tooltip: '파일 첨부',
                    style: IconButton.styleFrom(
                      backgroundColor: cs.surface,
                      foregroundColor: cs.onSurface,
                      minimumSize: const Size(36, 36),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 22),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: const InputDecoration(
                        hintText: '메시지를 입력하세요...',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    onPressed: _sendMessage,
                    tooltip: _streaming ? '중지' : '전송',
                    style: IconButton.styleFrom(
                      backgroundColor: _streaming ? cs.error : cs.primary,
                      foregroundColor: _streaming ? cs.onError : cs.onPrimary,
                      minimumSize: const Size(38, 38),
                    ),
                    icon: Icon(
                      _streaming
                          ? Icons.stop_rounded
                          : Icons.arrow_upward_rounded,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AgentSettingsResult {
  const _AgentSettingsResult({
    required this.model,
    required this.webSearch,
    required this.systemPrompt,
  });

  final String model;
  final bool webSearch;
  final String systemPrompt;
}

class _AgentSettingsSheet extends StatefulWidget {
  const _AgentSettingsSheet({
    required this.models,
    required this.defaultModel,
    required this.initialModel,
    required this.initialWebSearch,
    required this.initialSystemPrompt,
  });

  final List<AgentModelOption> models;
  final String defaultModel;
  final String initialModel;
  final bool initialWebSearch;
  final String initialSystemPrompt;

  @override
  State<_AgentSettingsSheet> createState() => _AgentSettingsSheetState();
}

class _AgentSettingsSheetState extends State<_AgentSettingsSheet> {
  late String _model;
  late bool _webSearch;
  late TextEditingController _promptCtrl;

  @override
  void initState() {
    super.initState();
    _model = widget.initialModel;
    _webSearch = widget.initialWebSearch;
    _promptCtrl = TextEditingController(text: widget.initialSystemPrompt);
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: cs.outlineVariant,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'AI 모델 및 에이전트 설정',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Gemini 모델 선택',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              for (final m in widget.models)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: m.id == _model
                        ? cs.primaryContainer.withValues(alpha: 0.55)
                        : cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _model = m.id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: m.id == _model
                                ? cs.primary.withValues(alpha: 0.55)
                                : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              m.id == _model
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                              size: 19,
                              color: m.id == _model
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    m.id,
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
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Material(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile(
                  value: _webSearch,
                  onChanged: (v) => setState(() => _webSearch = v),
                  title: const Text(
                    '실시간 웹 검색 (Google Search)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    '날씨, 최신 뉴스, 환율, 시세 등 실시간 정보를 자동 검색합니다.',
                    style: TextStyle(fontSize: 12),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '시스템 프롬프트 (선택)',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _promptCtrl,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: '비워두면 범용 AI 에이전트 기본 프롬프트가 적용됩니다.',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _model = widget.defaultModel;
                        _webSearch = true;
                        _promptCtrl.clear();
                      });
                    },
                    child: const Text('기본값 복원'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () {
                      Navigator.of(context).pop(
                        _AgentSettingsResult(
                          model: _model,
                          webSearch: _webSearch,
                          systemPrompt: _promptCtrl.text.trim(),
                        ),
                      );
                    },
                    child: const Text('저장'),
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

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    required this.isTyping,
    required this.onOpenSource,
    this.onCopy,
  });

  final AgentChatMessage message;
  final bool isTyping;
  final ValueChanged<String> onOpenSource;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isUser = message.isUser;

    final bgColor = isUser
        ? cs.primary
        : message.isError
            ? cs.errorContainer.withValues(alpha: 0.6)
            : cs.surfaceContainerLow;
    final textColor = isUser
        ? cs.onPrimary
        : message.isError
            ? cs.onErrorContainer
            : cs.onSurface;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.84,
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isUser ? 18 : 5),
              bottomRight: Radius.circular(isUser ? 5 : 18),
            ),
            border: isUser
                ? null
                : Border.all(
                    color: message.isError
                        ? cs.error.withValues(alpha: 0.35)
                        : cs.outlineVariant.withValues(alpha: 0.5),
                  ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isUser && message.attachments.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: message.text.isNotEmpty ? 8 : 0,
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final att in message.attachments)
                        if (att.previewBytes != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.memory(
                              Uint8List.fromList(att.previewBytes!),
                              width: 120,
                              height: 90,
                              fit: BoxFit.cover,
                            ),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.description_outlined,
                                  size: 13,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 160),
                                  child: Text(
                                    att.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
              if (message.text.isEmpty && isTyping)
                Text(
                  '검색 및 답변 생성 중...',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontStyle: FontStyle.italic,
                  ),
                )
              else if (message.text.isNotEmpty)
                SelectableText(
                  message.text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: textColor,
                    height: 1.5,
                  ),
                ),
              if (!isUser && message.sources.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final src in message.sources)
                        InkWell(
                          onTap: () => onOpenSource(src.uri),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.public_rounded,
                                  size: 12,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 4),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 160),
                                  child: Text(
                                    src.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: cs.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (onCopy != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      onTap: onCopy,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.copy_rounded,
                              size: 13,
                              color: cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '복사',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';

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
  static const String _prefDbToolsKey = 'choa_agent_db_tools';
  static const String _prefPromptKey = 'choa_agent_system_prompt';
  static const MethodChannel _speechChannel = MethodChannel('choa.info/speech');

  static const int _maxFiles = 5;
  static const int _maxFileBytes = 10 * 1024 * 1024;
  static const int _maxTotalBytes = 15 * 1024 * 1024;

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<AgentChatMessage> _messages = [];
  final List<AgentAttachmentData> _pendingAttachments = [];
  List<AgentModelOption> _models = AgentModelOption.defaultGemini4Models;
  String _defaultModel = AgentModelOption.defaultGemini4ModelId;
  String _selectedModel = AgentModelOption.defaultGemini4ModelId;
  bool _webSearchEnabled = true;
  bool _dbToolsEnabled = true;
  bool _dbConfigured = false;
  bool _dbConnected = false;
  List<String> _dbSchemas = const [];
  AgentGoogleStatusData _googleStatus = const AgentGoogleStatusData();
  String _customSystemPrompt = '';
  bool _configured = true;
  bool _statusLoaded = false;
  static const Duration _streamFlushInterval = Duration(milliseconds: 60);

  bool _streaming = false;
  bool _listening = false;
  StreamSubscription<AgentStreamEvent>? _streamSub;
  Timer? _streamFlushTimer;
  final StringBuffer _pendingDeltaBuffer = StringBuffer();
  int? _streamingReplyIndex;
  DateTime? _lastStreamFlushAt;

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
    _streamFlushTimer?.cancel();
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
      final savedDbTools = prefs.getBool(_prefDbToolsKey);
      final savedPrompt = prefs.getString(_prefPromptKey);
      setState(() {
        if (savedModel != null &&
            savedModel.isNotEmpty &&
            AgentModelOption.isGemini4OrHigher(savedModel)) {
          _selectedModel = savedModel;
        }
        if (savedSearch != null) {
          _webSearchEnabled = savedSearch;
        }
        if (savedDbTools != null) {
          _dbToolsEnabled = savedDbTools;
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
      await prefs.setBool(_prefDbToolsKey, _dbToolsEnabled);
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
      var migratedLegacyModel = false;
      setState(() {
        _statusLoaded = true;
        _configured = status.configured;
        _dbConfigured = status.dbConfigured;
        _dbConnected = status.dbConnected;
        _dbSchemas = status.dbSchemas;
        _googleStatus = status.google;
        _defaultModel = status.defaultModel;
        if (status.models.isNotEmpty) {
          _models = status.models;
        }
        final hasCurrent = _models.any((m) => m.id == _selectedModel);
        if (!hasCurrent || !AgentModelOption.isGemini4OrHigher(_selectedModel)) {
          _selectedModel = status.defaultModel;
          migratedLegacyModel = true;
        }
      });
      if (migratedLegacyModel) {
        await _savePrefs();
      }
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

  void _flushPendingDelta({bool forceScroll = false}) {
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    if (_pendingDeltaBuffer.isEmpty) {
      if (forceScroll) _scrollToBottom();
      return;
    }
    final chunk = _pendingDeltaBuffer.toString();
    _pendingDeltaBuffer.clear();
    final idx = _streamingReplyIndex;
    if (!mounted || idx == null || idx >= _messages.length) return;
    _lastStreamFlushAt = DateTime.now();
    setState(() {
      final cur = _messages[idx];
      _messages[idx] = cur.copyWith(
        text: cur.text + chunk,
        clearLiveToolStatus: true,
      );
    });
    _scrollToBottom();
  }

  void _enqueueStreamDelta(int replyIndex, String chunk) {
    _streamingReplyIndex = replyIndex;
    _pendingDeltaBuffer.write(chunk);
    final now = DateTime.now();
    final last = _lastStreamFlushAt;
    if (last == null || now.difference(last) >= _streamFlushInterval) {
      _flushPendingDelta();
      return;
    }
    if (_streamFlushTimer?.isActive == true) return;
    final remaining = _streamFlushInterval - now.difference(last);
    _streamFlushTimer = Timer(remaining, _flushPendingDelta);
  }

  void _stopStreaming() {
    _flushPendingDelta();
    _streamSub?.cancel();
    _streamSub = null;
    _streamingReplyIndex = null;
    _lastStreamFlushAt = null;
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
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    _pendingDeltaBuffer.clear();
    _streamingReplyIndex = null;
    _lastStreamFlushAt = null;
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
        api: widget.api,
        models: _models,
        defaultModel: _defaultModel,
        initialModel: _selectedModel,
        initialWebSearch: _webSearchEnabled,
        initialDbTools: _dbToolsEnabled,
        dbConfigured: _dbConfigured,
        dbConnected: _dbConnected,
        dbSchemas: _dbSchemas,
        initialGoogleStatus: _googleStatus,
        onGoogleStatusChanged: (next) {
          if (mounted) {
            setState(() => _googleStatus = next);
          }
        },
        initialSystemPrompt: _customSystemPrompt,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _selectedModel = result.model;
      _webSearchEnabled = result.webSearch;
      _dbToolsEnabled = result.dbTools;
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
        .map(
          (m) => AgentChatMessage(
            role: m.role,
            text: m.text,
            usedDbTools: m.usedDbTools,
          ),
        )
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
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    _pendingDeltaBuffer.clear();
    _streamingReplyIndex = replyIndex;
    _lastStreamFlushAt = null;

    _streamSub?.cancel();
    _streamSub = widget.api
        .streamAgentChat(
          messages: history,
          model: _selectedModel,
          webSearch: _webSearchEnabled,
          dbTools: _dbToolsEnabled,
          systemPrompt: _customSystemPrompt,
        )
        .listen(
      (event) {
        if (!mounted || replyIndex >= _messages.length) return;
        switch (event.type) {
          case AgentStreamEventType.toolStatus:
            _flushPendingDelta();
            final st = event.toolStatus;
            setState(() {
              final cur = _messages[replyIndex];
              _messages[replyIndex] = cur.copyWith(
                usedDbTools: true,
                liveToolStatus:
                    st != null && st.status == 'running' ? st : null,
                clearLiveToolStatus: st == null || st.status != 'running',
              );
            });
            _scrollToBottom();
            break;
          case AgentStreamEventType.tools:
            _flushPendingDelta();
            final list = event.tools ?? const [];
            if (list.isEmpty) return;
            setState(() {
              final cur = _messages[replyIndex];
              _messages[replyIndex] = cur.copyWith(
                tools: list,
                usedDbTools: true,
                clearLiveToolStatus: true,
              );
            });
            _scrollToBottom();
            break;
          case AgentStreamEventType.delta:
            final chunk = event.text ?? '';
            if (chunk.isEmpty) return;
            _enqueueStreamDelta(replyIndex, chunk);
            break;
          case AgentStreamEventType.sources:
            _flushPendingDelta();
            final list = event.sources ?? const [];
            if (list.isEmpty) return;
            setState(() {
              final cur = _messages[replyIndex];
              _messages[replyIndex] = cur.copyWith(sources: list);
            });
            _scrollToBottom();
            break;
          case AgentStreamEventType.error:
            _flushPendingDelta();
            final msg = event.message ?? 'AI 응답 오류가 발생했습니다.';
            setState(() {
              final cur = _messages[replyIndex];
              final nextText =
                  cur.text.isEmpty ? msg : '${cur.text}\n\n오류: $msg';
              _messages[replyIndex] = cur.copyWith(
                text: nextText,
                isError: true,
                clearLiveToolStatus: true,
              );
              _streaming = false;
            });
            _scrollToBottom();
            break;
          case AgentStreamEventType.done:
            _flushPendingDelta();
            setState(() {
              final cur = _messages[replyIndex];
              _messages[replyIndex] = cur.copyWith(
                usedDbTools: cur.usedDbTools || event.usedDbTools,
                clearLiveToolStatus: true,
              );
              _streaming = false;
            });
            _scrollToBottom();
            break;
        }
      },
      onError: (_) {
        if (!mounted || replyIndex >= _messages.length) return;
        _flushPendingDelta();
        setState(() {
          final cur = _messages[replyIndex];
          _messages[replyIndex] = cur.copyWith(
            text: cur.text.isEmpty
                ? '네트워크 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.'
                : cur.text,
            isError: cur.text.isEmpty,
            clearLiveToolStatus: true,
          );
          _streaming = false;
        });
      },
      onDone: () {
        if (!mounted) return;
        _flushPendingDelta();
        _streamingReplyIndex = null;
        _lastStreamFlushAt = null;
        setState(() => _streaming = false);
      },
    );
  }

  Future<void> _selectModel(String nextModelId) async {
    if (nextModelId == _selectedModel) return;
    setState(() => _selectedModel = nextModelId);
    await _savePrefs();
  }

  Future<void> _startVoiceInput() async {
    if (_streaming || _listening) return;
    setState(() => _listening = true);
    try {
      final spoken = await _speechChannel.invokeMethod<String>('listen', {
        'locale': 'ko-KR',
        'prompt': '무엇을 도와드릴까요?',
      });
      if (!mounted) return;
      final text = (spoken ?? '').trim();
      if (text.isNotEmpty) {
        final existing = _inputController.text.trim();
        final combined = existing.isEmpty ? text : '$existing $text';
        _inputController.value = TextEditingValue(
          text: combined,
          selection: TextSelection.collapsed(offset: combined.length),
        );
      }
    } on PlatformException catch (e) {
      if (mounted) {
        _showSnack(e.message ?? '음성 입력을 시작할 수 없습니다.');
      }
    } on MissingPluginException {
      if (mounted) {
        _showSnack('이 환경에서는 음성 입력을 지원하지 않습니다.');
      }
    } catch (_) {
      if (mounted) {
        _showSnack('음성 입력 중 오류가 발생했습니다.');
      }
    } finally {
      if (mounted) {
        setState(() => _listening = false);
      }
    }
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
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_dbToolsEnabled && _dbConnected)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.storage_rounded,
                                  size: 15,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'DB·Stock',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_dbToolsEnabled && _googleStatus.connected)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: cs.tertiaryContainer.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.apps_rounded,
                                  size: 15,
                                  color: cs.tertiary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Google',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onTertiaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_webSearchEnabled)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.public_rounded,
                                size: 15,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '웹검색',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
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
              IconButton(
                tooltip: 'AI 모델 설정',
                visualDensity: VisualDensity.compact,
                onPressed: _streaming ? null : _openAgentSettings,
                icon: const Icon(Icons.settings_outlined, size: 22),
              ),
              TextButton.icon(
                onPressed:
                    _messages.isEmpty && _pendingAttachments.isEmpty && !_streaming
                        ? null
                        : _startNewChat,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text(
                  '새 대화',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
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
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: cs.primary,
                            size: 30,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '무엇을 도와드릴까요?',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 22,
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
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _inputController,
                    minLines: 1,
                    maxLines: 4,
                    style: theme.textTheme.bodyLarge,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: const InputDecoration(
                      hintText: '메시지를 입력하세요...',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.fromLTRB(0, 4, 6, 10),
                    ),
                  ),
                  Row(
                    children: [
                      IconButton(
                        onPressed: _streaming ? null : _openAttachSheet,
                        tooltip: '파일 첨부',
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          backgroundColor: cs.surface,
                          foregroundColor: cs.onSurface,
                          minimumSize: const Size(38, 38),
                          padding: EdgeInsets.zero,
                        ),
                        icon: const Icon(Icons.add_rounded, size: 22),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: PopupMenuButton<String>(
                            enabled: !_streaming,
                            tooltip: 'Gemini 모델 선택',
                            initialValue: _selectedModel,
                            onSelected: _selectModel,
                            position: PopupMenuPosition.over,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            itemBuilder: (context) => [
                              for (final m in _models)
                                PopupMenuItem<String>(
                                  value: m.id,
                                  child: Row(
                                    children: [
                                      Icon(
                                        m.id == _selectedModel
                                            ? Icons.check_rounded
                                            : Icons.auto_awesome_outlined,
                                        size: 18,
                                        color: m.id == _selectedModel
                                            ? cs.primary
                                            : cs.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          m.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: m.id == _selectedModel
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                            child: Container(
                              height: 38,
                              padding: const EdgeInsets.symmetric(horizontal: 11),
                              decoration: BoxDecoration(
                                color: cs.surface.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: cs.outlineVariant.withValues(alpha: 0.55),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 16,
                                    color: cs.primary,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      _activeModelLabel(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelMedium?.copyWith(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: cs.onSurface,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 18,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: _streaming ? null : _startVoiceInput,
                        tooltip: '음성 입력',
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          backgroundColor: _listening
                              ? cs.errorContainer
                              : Colors.transparent,
                          foregroundColor: _listening
                              ? cs.error
                              : cs.onSurfaceVariant,
                          minimumSize: const Size(38, 38),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          _listening
                              ? Icons.mic_rounded
                              : Icons.mic_none_rounded,
                          size: 23,
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        onPressed: _sendMessage,
                        tooltip: _streaming ? '중지' : '전송',
                        style: IconButton.styleFrom(
                          backgroundColor: _streaming
                              ? cs.error
                              : ChoaColors.accentBg(context),
                          foregroundColor:
                              _streaming ? cs.onError : Colors.white,
                          minimumSize: const Size(38, 38),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          _streaming
                              ? Icons.stop_rounded
                              : Icons.arrow_upward_rounded,
                          size: 21,
                        ),
                      ),
                    ],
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
    required this.dbTools,
    required this.systemPrompt,
  });

  final String model;
  final bool webSearch;
  final bool dbTools;
  final String systemPrompt;
}

class _AgentSettingsSheet extends StatefulWidget {
  const _AgentSettingsSheet({
    required this.api,
    required this.models,
    required this.defaultModel,
    required this.initialModel,
    required this.initialWebSearch,
    required this.initialDbTools,
    required this.dbConfigured,
    required this.dbConnected,
    required this.dbSchemas,
    required this.initialGoogleStatus,
    required this.onGoogleStatusChanged,
    required this.initialSystemPrompt,
  });

  final ChoaApiClient api;
  final List<AgentModelOption> models;
  final String defaultModel;
  final String initialModel;
  final bool initialWebSearch;
  final bool initialDbTools;
  final bool dbConfigured;
  final bool dbConnected;
  final List<String> dbSchemas;
  final AgentGoogleStatusData initialGoogleStatus;
  final ValueChanged<AgentGoogleStatusData> onGoogleStatusChanged;
  final String initialSystemPrompt;

  @override
  State<_AgentSettingsSheet> createState() => _AgentSettingsSheetState();
}

class _AgentSettingsSheetState extends State<_AgentSettingsSheet>
    with WidgetsBindingObserver {
  late String _model;
  late bool _webSearch;
  late bool _dbTools;
  late AgentGoogleStatusData _googleStatus;
  bool _googleBusy = false;
  String? _googleNotice;
  late TextEditingController _promptCtrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _model = widget.initialModel;
    _webSearch = widget.initialWebSearch;
    _dbTools = widget.initialDbTools;
    _googleStatus = widget.initialGoogleStatus;
    _promptCtrl = TextEditingController(text: widget.initialSystemPrompt);
    _refreshGoogleStatus(silent: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _promptCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshGoogleStatus(silent: true);
    }
  }

  Future<void> _refreshGoogleStatus({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _googleBusy = true;
        _googleNotice = null;
      });
    }
    try {
      final next = await widget.api.getAgentGoogleStatus();
      if (!mounted) return;
      setState(() => _googleStatus = next);
      widget.onGoogleStatusChanged(next);
    } catch (e) {
      if (!silent && mounted) {
        setState(() => _googleNotice = 'Google 연동 상태 확인 실패: $e');
      }
    } finally {
      if (!silent && mounted) {
        setState(() => _googleBusy = false);
      }
    }
  }

  Future<void> _connectGoogle() async {
    if (_googleBusy) return;
    setState(() {
      _googleBusy = true;
      _googleNotice = null;
    });
    try {
      final authUrl = await widget.api.getAgentGoogleAuthUrl();
      final uri = Uri.tryParse(authUrl);
      if (uri == null) {
        throw const ChoaApiException(
          statusCode: 500,
          message: '유효하지 않은 Google 인증 URL입니다.',
        );
      }
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (launched) {
        setState(() {
          _googleNotice = '브라우저에서 Google 로그인을 완료한 뒤 앱으로 돌아오면 자동으로 반영됩니다.';
        });
      } else {
        setState(() {
          _googleNotice = '외부 브라우저를 열지 못했습니다.';
        });
      }
    } on ChoaApiException catch (e) {
      if (mounted) {
        setState(() => _googleNotice = e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _googleNotice = 'Google 연결을 시작하지 못했습니다.');
      }
    } finally {
      if (mounted) {
        setState(() => _googleBusy = false);
      }
    }
  }

  Future<void> _disconnectGoogle() async {
    if (_googleBusy) return;
    setState(() {
      _googleBusy = true;
      _googleNotice = null;
    });
    try {
      final next = await widget.api.disconnectAgentGoogle();
      if (!mounted) return;
      setState(() {
        _googleStatus = next;
        _googleNotice = 'Google 계정 연결을 해제했습니다.';
      });
      widget.onGoogleStatusChanged(next);
    } on ChoaApiException catch (e) {
      if (mounted) {
        setState(() => _googleNotice = e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _googleNotice = 'Google 연결 해제 중 오류가 발생했습니다.');
      }
    } finally {
      if (mounted) {
        setState(() => _googleBusy = false);
      }
    }
  }

  String _googleStatusText() {
    if (_googleStatus.connected) {
      final label = _googleStatus.email ?? 'Google 계정';
      return '● 연결됨 ($label) · Calendar · Todo · Drive · Gmail';
    }
    if (_googleStatus.configured) {
      return '○ 미연결 — 연결 후 Calendar · Todo · Drive · Gmail 실시간 연동 가능';
    }
    return '○ 설정 필요 — ${_googleStatus.missingReason ?? "public.app_settings 확인 필요"}';
  }

  String _dbStatusText() {
    if (widget.dbConnected) {
      final schemas = widget.dbSchemas.isNotEmpty
          ? widget.dbSchemas.join(' · ')
          : 'fin · doc · stock · work';
      return '● PostgreSQL 연결됨 ($schemas) + 실시간 Stock API';
    }
    if (widget.dbConfigured) {
      return '○ DB 연결 확인 실패 · 실시간 Stock API 사용 가능';
    }
    return '○ 실시간 Stock API 사용 가능 (DB 미연결)';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final maxHeight = MediaQuery.of(context).size.height * 0.85;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 14 + bottomInset),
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
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Gemini 4+ 모델 선택',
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
                                : cs.surfaceContainerHighest
                                    .withValues(alpha: 0.45),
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
                                      size: 20,
                                      color: m.id == _model
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            m.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            m.id,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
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
                        color: cs.surfaceContainerHighest
                            .withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: SwitchListTile(
                          value: _webSearch,
                          onChanged: (v) => setState(() => _webSearch = v),
                          title: const Text(
                            '실시간 웹 검색 (Google Search)',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: const Text(
                            '날씨, 최신 뉴스, 환율, 시세 등 실시간 정보를 자동 검색합니다.',
                            style: TextStyle(fontSize: 13),
                          ),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 12),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: cs.surfaceContainerHighest
                            .withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: SwitchListTile(
                          value: _dbTools,
                          onChanged: (v) => setState(() => _dbTools = v),
                          title: const Text(
                            '내 데이터 연동 (DB + 실시간 Stock API)',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            'fin 가계부 · doc 메모 DB 조회·수정 및 stock 실시간 잔고·즐겨찾기를 지원합니다.\n${_dbStatusText()}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 12),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: cs.surfaceContainerHighest
                            .withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Google 연동 (Calendar · Todo · Drive · Gmail · YouTube · Maps)',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '연동 상태 새로고침',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _googleBusy
                                        ? null
                                        : () => _refreshGoogleStatus(),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                'Choa AI가 내 캘린더·할 일(Tasks) 조회/관리, 드라이브·Gmail·YouTube 재생목록/영상 요약(Doc 저장), Google 지도·이동시간 조회를 지원합니다.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _googleStatusText(),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: _googleStatus.connected
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                              if (_googleNotice != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  _googleNotice!,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: cs.tertiary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (_googleStatus.connected)
                                    OutlinedButton.icon(
                                      onPressed: _googleBusy
                                          ? null
                                          : _connectGoogle,
                                      icon: const Icon(
                                        Icons.sync_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('계정 다시 연결'),
                                    )
                                  else
                                    FilledButton.icon(
                                      onPressed:
                                          (_googleBusy ||
                                                  !_googleStatus.configured)
                                              ? null
                                              : _connectGoogle,
                                      icon: const Icon(
                                        Icons.link_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Google 계정 연결'),
                                    ),
                                  if (_googleStatus.connected)
                                    TextButton(
                                      onPressed: _googleBusy
                                          ? null
                                          : _disconnectGoogle,
                                      child: const Text('연결 해제'),
                                    ),
                                ],
                              ),
                            ],
                          ),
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
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _model = widget.defaultModel;
                        _webSearch = true;
                        _dbTools = true;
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
                          dbTools: _dbTools,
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
        ? ChoaColors.accentBg(context)
        : message.isError
            ? cs.errorContainer.withValues(alpha: 0.6)
            : cs.surfaceContainerLow;
    final textColor = isUser
        ? Colors.white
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
              if (!isUser && isTyping && message.liveToolStatus != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          message.liveToolStatus!.write
                              ? Icons.edit_rounded
                              : Icons.storage_rounded,
                          size: 13,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            '${message.liveToolStatus!.label} 중...',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (message.text.isEmpty && isTyping && message.liveToolStatus == null)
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
              if (!isUser && message.tools.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tool in message.tools)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: !tool.ok
                                ? cs.errorContainer.withValues(alpha: 0.6)
                                : tool.write
                                    ? Colors.amber.withValues(alpha: 0.16)
                                    : Colors.teal.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                !tool.ok
                                    ? Icons.warning_amber_rounded
                                    : tool.write
                                        ? Icons.edit_rounded
                                        : Icons.storage_rounded,
                                size: 12,
                                color: !tool.ok
                                    ? cs.error
                                    : tool.write
                                        ? Colors.amber.shade800
                                        : Colors.teal.shade700,
                              ),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 210),
                                child: Text(
                                  tool.summary.isNotEmpty
                                      ? '${tool.label} · ${tool.summary}'
                                      : tool.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: !tool.ok
                                        ? cs.onErrorContainer
                                        : cs.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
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

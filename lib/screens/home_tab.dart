import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<AgentChatMessage> _messages = [];
  List<AgentModelOption> _models = const [
    AgentModelOption(id: 'gemini-3.5-flash-lite', label: 'Gemini 3.5 Flash-Lite'),
  ];
  String _selectedModel = 'gemini-3.5-flash-lite';
  bool _configured = true;
  bool _statusLoaded = false;
  bool _streaming = false;
  StreamSubscription<AgentStreamEvent>? _streamSub;

  @override
  void initState() {
    super.initState();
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

  Future<void> _loadStatus() async {
    try {
      final status = await widget.api.getAgentStatus();
      if (!mounted) return;
      setState(() {
        _statusLoaded = true;
        _configured = status.configured;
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
    });
  }

  void _sendMessage() {
    if (_streaming) {
      _stopStreaming();
      return;
    }

    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    _inputController.clear();
    final history = _messages
        .where((m) => !m.isError && m.text.trim().isNotEmpty)
        .toList();
    history.add(AgentChatMessage(role: 'user', text: text));

    setState(() {
      _messages.add(AgentChatMessage(role: 'user', text: text));
      _messages.add(const AgentChatMessage(role: 'model', text: ''));
      _streaming = true;
    });
    _scrollToBottom();

    final replyIndex = _messages.length - 1;

    _streamSub?.cancel();
    _streamSub = widget.api
        .streamAgentChat(messages: history, model: _selectedModel)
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
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('답변을 복사했습니다.'),
          duration: Duration(seconds: 1),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _models.any((m) => m.id == _selectedModel)
                          ? _selectedModel
                          : _models.first.id,
                      isDense: true,
                      isExpanded: true,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                      items: _models
                          .map(
                            (m) => DropdownMenuItem<String>(
                              value: m.id,
                              child: Text(
                                m.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _streaming
                          ? null
                          : (val) {
                              if (val != null) {
                                setState(() => _selectedModel = val);
                              }
                            },
                    ),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _messages.isEmpty && !_streaming ? null : _startNewChat,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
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
                      onCopy: msg.isUser || msg.text.isEmpty || isTyping
                          ? null
                          : () => _copyMessage(msg.text),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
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

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    required this.isTyping,
    this.onCopy,
  });

  final AgentChatMessage message;
  final bool isTyping;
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
              if (message.text.isEmpty && isTyping)
                Text(
                  '생각하는 중...',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontStyle: FontStyle.italic,
                  ),
                )
              else
                SelectableText(
                  message.text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: textColor,
                    height: 1.5,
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

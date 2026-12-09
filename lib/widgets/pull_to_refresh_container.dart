import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Pull-to-refresh wrapper designed for platform views such as [WebViewWidget]
/// that handle scrolling natively instead of emitting Flutter scroll events.
class PullToRefreshContainer extends StatefulWidget {
  const PullToRefreshContainer({
    super.key,
    required this.child,
    required this.onRefresh,
    required this.canPullToRefresh,
  });

  final Widget child;
  final Future<void> Function() onRefresh;
  final bool Function() canPullToRefresh;

  @override
  State<PullToRefreshContainer> createState() => _PullToRefreshContainerState();
}

class _PullToRefreshContainerState extends State<PullToRefreshContainer> {
  static const double _dragSlop = 12.0;
  static const double _triggerThreshold = 72.0;
  static const double _maxPullOffset = 112.0;
  static const double _dampingFactor = 0.5;

  int? _activePointer;
  int _pointerCount = 0;
  Offset _startPosition = Offset.zero;
  bool _isTrackingPull = false;
  bool _hasReachedThreshold = false;
  bool _isRefreshing = false;
  double _pullOffset = 0.0;

  void _handlePointerDown(PointerDownEvent event) {
    _pointerCount++;
    if (_pointerCount > 1) {
      _cancelPull();
      return;
    }
    if (_isRefreshing) return;

    _activePointer = event.pointer;
    _startPosition = event.position;
    _isTrackingPull = widget.canPullToRefresh();
    _hasReachedThreshold = false;
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_isRefreshing || !_isTrackingPull || event.pointer != _activePointer) {
      return;
    }

    if (!widget.canPullToRefresh()) {
      _cancelPull();
      return;
    }

    final dx = event.position.dx - _startPosition.dx;
    final dy = event.position.dy - _startPosition.dy;

    if (_pullOffset == 0.0) {
      if (dy <= 0 && dy.abs() > _dragSlop) {
        _isTrackingPull = false;
        return;
      }
      if (dx.abs() > _dragSlop && dx.abs() > dy) {
        _isTrackingPull = false;
        return;
      }
      if (dy <= _dragSlop || dy <= dx.abs() * 1.4) {
        return;
      }
    }

    final effectiveDrag = (dy - _dragSlop).clamp(0.0, double.infinity);
    final nextOffset = (effectiveDrag * _dampingFactor).clamp(
      0.0,
      _maxPullOffset,
    );

    if (nextOffset >= _triggerThreshold && !_hasReachedThreshold) {
      _hasReachedThreshold = true;
      HapticFeedback.lightImpact();
    } else if (nextOffset < _triggerThreshold && _hasReachedThreshold) {
      _hasReachedThreshold = false;
    }

    if (nextOffset != _pullOffset) {
      setState(() {
        _pullOffset = nextOffset;
      });
    }
  }

  Future<void> _handlePointerUp(PointerUpEvent event) async {
    _pointerCount = (_pointerCount - 1).clamp(0, 10);
    if (event.pointer != _activePointer) return;

    final shouldRefresh =
        !_isRefreshing && _isTrackingPull && _pullOffset >= _triggerThreshold;

    _activePointer = null;
    _isTrackingPull = false;
    _hasReachedThreshold = false;

    if (shouldRefresh) {
      setState(() {
        _isRefreshing = true;
        _pullOffset = _triggerThreshold;
      });
      try {
        await widget.onRefresh();
      } finally {
        if (mounted) {
          setState(() {
            _isRefreshing = false;
            _pullOffset = 0.0;
          });
        }
      }
    } else if (_pullOffset > 0.0) {
      setState(() {
        _pullOffset = 0.0;
      });
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    _pointerCount = (_pointerCount - 1).clamp(0, 10);
    if (event.pointer == _activePointer) {
      _cancelPull();
    }
  }

  void _cancelPull() {
    _activePointer = null;
    _isTrackingPull = false;
    _hasReachedThreshold = false;
    if (_pullOffset > 0.0 && !_isRefreshing) {
      setState(() {
        _pullOffset = 0.0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final showIndicator = _isRefreshing || _pullOffset > 0.0;
    final progress = (_pullOffset / _triggerThreshold).clamp(0.0, 1.0);
    final indicatorTop = _isRefreshing ? 16.0 : (_pullOffset - 44.0).clamp(-44.0, 68.0);
    final colorScheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _handlePointerDown,
          onPointerMove: _handlePointerMove,
          onPointerUp: _handlePointerUp,
          onPointerCancel: _handlePointerCancel,
          child: widget.child,
        ),
        if (showIndicator)
          Positioned(
            top: indicatorTop,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 120),
                  opacity: _isRefreshing ? 1.0 : progress.clamp(0.25, 1.0),
                  child: RefreshProgressIndicator(
                    value: _isRefreshing ? null : progress,
                    color: _isRefreshing || progress >= 1.0
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    backgroundColor: colorScheme.surfaceContainerHigh,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

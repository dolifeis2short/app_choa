import 'package:material_ui/material_ui.dart';

/// Compact bottom toolbar providing standard browser navigation controls.
class BrowserBottomBar extends StatelessWidget {
  const BrowserBottomBar({
    super.key,
    required this.canGoBack,
    required this.canGoForward,
    required this.isLoading,
    required this.onBack,
    required this.onForward,
    required this.onHome,
    required this.onReload,
    required this.onOpenExternal,
  });

  final bool canGoBack;
  final bool canGoForward;
  final bool isLoading;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onHome;
  final VoidCallback onReload;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: colorScheme.surface,
      elevation: 2,
      child: SafeArea(
        top: false,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              IconButton(
                tooltip: '뒤로',
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                onPressed: canGoBack ? onBack : null,
              ),
              IconButton(
                tooltip: '앞으로',
                icon: const Icon(Icons.arrow_forward_ios_rounded, size: 20),
                onPressed: canGoForward ? onForward : null,
              ),
              IconButton(
                tooltip: '홈 (choa.info)',
                icon: const Icon(Icons.home_outlined, size: 23),
                onPressed: onHome,
              ),
              IconButton(
                tooltip: isLoading ? '로딩 중' : '새로고침',
                icon: Icon(
                  isLoading ? Icons.close_rounded : Icons.refresh_rounded,
                  size: 23,
                ),
                onPressed: onReload,
              ),
              IconButton(
                tooltip: '외부 브라우저로 열기',
                icon: const Icon(Icons.open_in_browser_rounded, size: 22),
                onPressed: onOpenExternal,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

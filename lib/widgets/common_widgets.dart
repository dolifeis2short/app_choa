import 'package:material_ui/material_ui.dart';

import '../models/choa_models.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ChoaColors.liveGreen.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: ChoaColors.liveGreen),
          SizedBox(width: 4),
          Text(
            'LIVE',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: ChoaColors.liveGreen,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class StarFavoriteButton extends StatelessWidget {
  const StarFavoriteButton({
    super.key,
    required this.isFavorite,
    required this.busy,
    required this.onPressed,
    this.tooltip,
  });

  final bool isFavorite;
  final bool busy;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: busy ? null : onPressed,
      tooltip: tooltip ?? (isFavorite ? '즐겨찾기 해제' : '즐겨찾기 추가'),
      visualDensity: VisualDensity.compact,
      icon: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
              color: isFavorite ? ChoaColors.starActive : cs.onSurfaceVariant,
              size: 24,
            ),
    );
  }
}

class EtfCategoryPill extends StatelessWidget {
  const EtfCategoryPill({super.key, required this.category});

  final String category;

  static String badgeText(String category) {
    switch (category) {
      case '4x':
        return '+4X';
      case '3x':
        return '+3X';
      case '2x':
        return '+2X';
      case '1x':
        return '1X';
      case '-1x':
        return '-1X';
      case '-2x':
        return '-2X';
      case '-3x':
        return '-3X';
      default:
        return '기타';
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: ChoaColors.etfBadgeBg(category, brightness),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        badgeText(category),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: ChoaColors.etfBadgeFg(category, brightness),
        ),
      ),
    );
  }
}

class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.message,
    this.isError = false,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = isError
        ? cs.errorContainer.withValues(alpha: 0.7)
        : cs.primaryContainer.withValues(alpha: 0.6);
    final fg = isError ? cs.onErrorContainer : cs.onPrimaryContainer;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.info_outline_rounded,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                color: fg,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Native bottom sheet showing account profile, session info, theme switch, and logout.
class ProfileBottomSheet extends StatelessWidget {
  const ProfileBottomSheet({
    super.key,
    required this.session,
    this.profile,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onLogout,
  });

  final UserSessionInfo session;
  final UserProfile? profile;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: cs.outlineVariant,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: cs.primaryContainer,
                  child: Text(
                    (session.displayName.isNotEmpty
                            ? session.displayName[0]
                            : 'C')
                        .toUpperCase(),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.displayName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '@${session.username} · choa.info (공용 SSO)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '세션 만료 시각: ${formatDateTimeShort(profile?.sessionExpiresAt ?? session.expiresAt)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  if ((profile?.tokenPreview ?? session.tokenPreview) != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '세션 토큰: ${profile?.tokenPreview ?? session.tokenPreview}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text(
              '화면 테마',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('시스템'),
                  icon: Icon(Icons.brightness_auto_rounded, size: 16),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('라이트'),
                  icon: Icon(Icons.light_mode_rounded, size: 16),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('다크'),
                  icon: Icon(Icons.dark_mode_rounded, size: 16),
                ),
              ],
              selected: {themeMode},
              onSelectionChanged: (set) {
                if (set.isNotEmpty) onThemeModeChanged(set.first);
              },
            ),
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              onPressed: () {
                Navigator.of(context).pop();
                onLogout();
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: cs.error,
              ),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('로그아웃'),
            ),
          ],
        ),
      ),
    );
  }
}

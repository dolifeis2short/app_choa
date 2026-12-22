import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/choa_models.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

/// Standard Forui card container used across Home / Stock / Fin / Doc / Work / Me
/// so every service shares identical surface color, border, and padding in Light & Dark mode.
class ChoaSectionCard extends StatelessWidget {
  const ChoaSectionCard({
    super.key,
    required this.child,
    this.padding = ChoaLayout.cardPadding,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final fColors = context.theme.colors;
    return FCard(
      style: borderColor != null
          ? .delta(
              decoration: .value(
                ShapeDecoration(
                  color: fColors.card,
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                    side: BorderSide(color: borderColor!, width: 1),
                  ),
                ),
              ),
            )
          : const .context(),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}

/// Consistent section header row with optional leading icon, count badge, and trailing action.
class ChoaSectionHeader extends StatelessWidget {
  const ChoaSectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.badgeText,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final String? badgeText;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fColors = context.theme.colors;
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 17, color: fColors.primary),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (badgeText != null && badgeText!.isNotEmpty) ...[
                const SizedBox(width: 6),
                FBadge(
                  variant: .secondary,
                  style: .delta(
                    padding: .value(
                      const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                    ),
                    labelTextStyle: .value(
                      TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: fColors.secondaryForeground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  child: Text(badgeText!),
                ),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Consistent Forui status badge pill across all service tabs.
class ChoaStatusPill extends StatelessWidget {
  const ChoaStatusPill({
    super.key,
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FBadge(
      variant: .secondary,
      style: .delta(
        decoration: .value(
          BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        padding: .value(const EdgeInsets.symmetric(horizontal: 8, vertical: 3)),
        labelTextStyle: .value(
          TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return FBadge(
      variant: .secondary,
      style: .delta(
        decoration: .value(
          BoxDecoration(
            color: ChoaColors.liveGreen.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        padding: .value(const EdgeInsets.symmetric(horizontal: 8, vertical: 3)),
        labelTextStyle: .value(
          const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: ChoaColors.liveGreen,
            letterSpacing: 0.4,
          ),
        ),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: ChoaColors.liveGreen),
          SizedBox(width: 4),
          Text('LIVE'),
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
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
              color: isFavorite ? ChoaColors.starActive : cs.onSurfaceVariant,
              size: 26,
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ChoaColors.etfBadgeBg(category, brightness),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        badgeText(category),
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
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
    return FAlert(
      variant: isError ? .destructive : .primary,
      icon: Icon(isError ? FLucideIcons.circleAlert : FLucideIcons.info),
      title: Text(
        message,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          height: 1.4,
        ),
      ),
    );
  }
}

/// Forui-styled bottom sheet showing account profile, session info, theme switch, and logout.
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
    final fColors = context.theme.colors;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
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
                  color: fColors.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fColors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: fColors.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    (session.displayName.isNotEmpty
                            ? session.displayName[0]
                            : 'C')
                        .toUpperCase(),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: fColors.primary,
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
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        '@${session.username} · choa.info (공용 SSO)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: fColors.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FCard(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '세션 만료 시각: ${formatDateTimeShort(profile?.sessionExpiresAt ?? session.expiresAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fColors.mutedForeground,
                      ),
                    ),
                    if ((profile?.tokenPreview ?? session.tokenPreview) != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '세션 토큰: ${profile?.tokenPreview ?? session.tokenPreview}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: fColors.mutedForeground,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '화면 테마',
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('시스템'),
                  icon: Icon(FLucideIcons.monitor, size: 15),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('라이트'),
                  icon: Icon(FLucideIcons.sun, size: 15),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('다크'),
                  icon: Icon(FLucideIcons.moon, size: 15),
                ),
              ],
              selected: {themeMode},
              onSelectionChanged: (set) {
                if (set.isNotEmpty) onThemeModeChanged(set.first);
              },
            ),
            const SizedBox(height: 16),
            const FDivider(style: .delta(padding: .value(EdgeInsets.zero))),
            const SizedBox(height: 14),
            FButton(
              variant: .destructive,
              prefix: const Icon(FLucideIcons.logOut, size: 16),
              onPress: () {
                Navigator.of(context).pop();
                onLogout();
              },
              child: const Text('로그아웃'),
            ),
          ],
        ),
      ),
    );
  }
}

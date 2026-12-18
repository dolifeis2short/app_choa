import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

final _krwFmt = NumberFormat('#,##0', 'ko_KR');

String formatKrw(int amount) => '${_krwFmt.format(amount)}원';

String formatSignedKrw(int amount) {
  if (amount > 0) return '+${_krwFmt.format(amount)}원';
  if (amount < 0) return '-${_krwFmt.format(amount.abs())}원';
  return '0원';
}

String formatCompactKrw(int amount) {
  final abs = amount.abs();
  final sign = amount < 0 ? '-' : '';
  if (abs >= 100000000) {
    return '$sign${(abs / 100000000).toStringAsFixed(1)}억';
  }
  if (abs >= 10000) {
    final man = abs / 10000;
    return man >= 100
        ? '$sign${man.round()}만'
        : '$sign${man.toStringAsFixed(man == man.roundToDouble() ? 0 : 1)}만';
  }
  return '$sign${_krwFmt.format(abs)}';
}

String formatCalendarKrw(int absAmount) {
  final abs = absAmount.abs();
  if (abs >= 100000000) {
    final eok = abs / 100000000;
    return '${eok.toStringAsFixed(1)}억';
  }
  if (abs >= 1000000) {
    return '${(abs / 10000).round()}만';
  }
  if (abs >= 10000) {
    final man = abs / 10000;
    final formatted =
        man == man.roundToDouble() ? '${man.round()}' : man.toStringAsFixed(1);
    return '$formatted만';
  }
  return _krwFmt.format(abs);
}

String koreanWeekdayLabel(int weekday) {
  return switch (weekday) {
    DateTime.monday => '월',
    DateTime.tuesday => '화',
    DateTime.wednesday => '수',
    DateTime.thursday => '목',
    DateTime.friday => '금',
    DateTime.saturday => '토',
    DateTime.sunday => '일',
    _ => '',
  };
}

String formatMonthLabel(String ym) {
  if (ym.isEmpty || ym.toUpperCase() == 'ALL') return '전체';
  final parts = ym.split('-');
  if (parts.length == 2) {
    final m = int.tryParse(parts[1]);
    if (m != null) return '${parts[0].substring(2)}.$m월';
  }
  return ym;
}

/// Filters out noisy auto-captured card/cumulative metadata
/// (e.g. "[자동수집] · 원더카드2.0 FREE(3*4*) · 누적 180,680원")
/// while preserving any genuine user-written memo text.
String formatFinDisplayMemo(String memo) {
  final raw = memo.replaceAll('[명세서병합]', '').trim();
  if (raw.isEmpty) return '';
  if (!raw.startsWith('[자동수집')) return raw;
  final parts = raw
      .split(RegExp(r'\s*·\s*'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .where((p) {
        if (p.startsWith('[자동수집')) return false;
        if (RegExp(r'\(\d+\*\d+\*\)$').hasMatch(p)) return false;
        if (RegExp(r'^카드\s+\d+\*\d+\*$').hasMatch(p)) return false;
        if (RegExp(r'^누적\s+[\d,]+원$').hasMatch(p)) return false;
        if (RegExp(r'^\d+개월\s*할부$').hasMatch(p)) return false;
        return true;
      })
      .toList();
  return parts.join(' · ');
}

const Map<String, Color> kFinCategoryColors = {
  '소득': Color(0xFF16A34A),
  '이체': Color(0xFF6366F1),
  '식사': Color(0xFF3182F6),
  '카페/간식': Color(0xFFF59E0B),
  '교통': Color(0xFF0EA5E9),
  '생활': Color(0xFF10B981),
  '문화/여가': Color(0xFFEC4899),
  '자동차': Color(0xFF6366F1),
  '의료/건강': Color(0xFFEF4444),
  '의복/미용': Color(0xFFF97316),
  '주거/통신': Color(0xFF14B8A6),
  '여행/숙박': Color(0xFF8B5CF6),
  '교육': Color(0xFF2563EB),
  '육아': Color(0xFF84CC16),
  '경조사': Color(0xFF64748B),
  '쇼핑': Color(0xFFD946EF),
  '구독/고정비': Color(0xFF06B6D4),
  '금융/세금': Color(0xFF475569),
  '미분류': Color(0xFF94A3B8),
};

const List<Color> kFinFallbackPalette = [
  Color(0xFF3182F6),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFFEF4444),
  Color(0xFF0EA5E9),
  Color(0xFFEC4899),
  Color(0xFF14B8A6),
  Color(0xFF64748B),
];

Color finCategoryColor(String category, [int index = 0]) {
  return kFinCategoryColors[category] ??
      kFinFallbackPalette[index % kFinFallbackPalette.length];
}

Color parseHexColor(String hex, [Color fallback = const Color(0xFF3182F6)]) {
  final clean = hex.replaceFirst('#', '').trim();
  if (clean.length == 6) {
    final v = int.tryParse('FF$clean', radix: 16);
    if (v != null) return Color(v);
  }
  return fallback;
}

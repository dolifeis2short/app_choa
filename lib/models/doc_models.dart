// Models for the native Doc (doc.choa.info) personal memo & blog posting tabs.

const String kDocUncategorized = '미분류';

const List<String> kDocDefaultCategories = [
  '투자 · 주식',
  '개발 · 인프라',
  '일상 · 메모',
  '독서 · 스크랩',
  kDocUncategorized,
];

int _docToInt(dynamic value, [int fallback = 0]) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value.toString().trim()) ?? fallback;
}

class DocPostItem {
  const DocPostItem({
    required this.id,
    required this.slug,
    required this.title,
    required this.category,
    required this.tags,
    required this.body,
    required this.status,
    required this.visibility,
    required this.isPinned,
    required this.createdAt,
    required this.updatedAt,
    this.isSummary = false,
  });

  final int id;
  final String slug;
  final String title;
  final String category;
  final List<String> tags;
  final String body;
  final String status; // published | draft
  final String visibility; // private | public
  final bool isPinned;
  final String createdAt;
  final String updatedAt;
  final bool isSummary;

  bool get isDraft => status == 'draft';
  bool get isPublic => visibility == 'public' && status == 'published';

  String get publicUrl =>
      'https://doc.choa.info/post.html?slug=${Uri.encodeQueryComponent(slug)}';

  String get plainSnippet {
    final cleaned = body
        .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]+\)'), ' [이미지] ')
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' [코드] ')
        .replaceAll(RegExp(r'[#>*`\[\]_~]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length <= 120) return cleaned;
    return '${cleaned.substring(0, 120)}…';
  }

  String get formattedUpdatedAt => formatDocDateTime(updatedAt);

  factory DocPostItem.fromJson(
    Map<String, dynamic> json, {
    bool summaryOnly = false,
  }) {
    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final rawCategory = (json['category'] ?? '').toString().trim();
    final hasBodyField = json.containsKey('body') && json['body'] != null;
    final isSummary = summaryOnly ||
        json['summaryOnly'] == true ||
        json['bodyTruncated'] == true ||
        !hasBodyField;

    return DocPostItem(
      id: _docToInt(json['id']),
      slug: (json['slug'] ?? '').toString(),
      title: (json['title'] ?? '제목 없는 메모').toString(),
      category: rawCategory.isEmpty ? kDocUncategorized : rawCategory,
      tags: tags,
      body: (json['body'] ?? '').toString(),
      status: (json['status'] ?? 'published').toString(),
      visibility: (json['visibility'] ?? 'private').toString(),
      isPinned: json['is_pinned'] == true || json['isPinned'] == true,
      createdAt: (json['created_at'] ?? json['createdAt'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? json['updatedAt'] ?? '').toString(),
      isSummary: isSummary,
    );
  }
}

class DocTagCount {
  const DocTagCount({required this.tag, required this.count});

  final String tag;
  final int count;

  factory DocTagCount.fromJson(Map<String, dynamic> json) {
    return DocTagCount(
      tag: (json['tag'] ?? '').toString(),
      count: _docToInt(json['count']),
    );
  }
}

class DocCategoryItem {
  const DocCategoryItem({
    required this.id,
    required this.name,
    required this.sortOrder,
    required this.postCount,
    required this.isProtected,
  });

  final int id;
  final String name;
  final int sortOrder;
  final int postCount;
  final bool isProtected;

  factory DocCategoryItem.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] ?? '').toString().trim();
    return DocCategoryItem(
      id: _docToInt(json['id']),
      name: name,
      sortOrder: _docToInt(json['sortOrder'] ?? json['sort_order'], 100),
      postCount: _docToInt(json['postCount'] ?? json['post_count']),
      isProtected: json['isProtected'] == true || name == kDocUncategorized,
    );
  }
}

class DocCategoryRenameResult {
  const DocCategoryRenameResult({
    required this.item,
    required this.oldName,
    required this.updatedPosts,
  });

  final DocCategoryItem item;
  final String oldName;
  final int updatedPosts;

  factory DocCategoryRenameResult.fromJson(Map<String, dynamic> json) {
    final rawItem = json['item'];
    final item = rawItem is Map<String, dynamic>
        ? DocCategoryItem.fromJson(rawItem)
        : DocCategoryItem.fromJson(json);
    return DocCategoryRenameResult(
      item: item,
      oldName: (json['oldName'] ?? '').toString(),
      updatedPosts: _docToInt(json['updatedPosts']),
    );
  }
}

class DocCategoryDeleteResult {
  const DocCategoryDeleteResult({
    required this.deletedId,
    required this.deletedName,
    required this.fallbackCategory,
    required this.movedPosts,
  });

  final int deletedId;
  final String deletedName;
  final String fallbackCategory;
  final int movedPosts;

  factory DocCategoryDeleteResult.fromJson(Map<String, dynamic> json) {
    return DocCategoryDeleteResult(
      deletedId: _docToInt(json['deletedId']),
      deletedName: (json['deletedName'] ?? '').toString(),
      fallbackCategory:
          (json['fallbackCategory'] ?? kDocUncategorized).toString(),
      movedPosts: _docToInt(json['movedPosts']),
    );
  }
}

class DocMonthCount {
  const DocMonthCount({required this.month, required this.count});

  final String month;
  final int count;

  factory DocMonthCount.fromJson(Map<String, dynamic> json) {
    return DocMonthCount(
      month: (json['month'] ?? '').toString(),
      count: _docToInt(json['count']),
    );
  }
}

class DocPostsResponse {
  const DocPostsResponse({
    required this.totalAll,
    required this.categoryCounts,
    required this.defaultCategories,
    required this.tagCounts,
    required this.items,
    this.total,
    this.page = 1,
    this.limit = 10,
    this.totalPages = 1,
    this.months = const [],
  });

  final int totalAll;
  final int? total;
  final int page;
  final int limit;
  final int totalPages;
  final List<DocMonthCount> months;
  final Map<String, int> categoryCounts;
  final List<String> defaultCategories;
  final List<DocTagCount> tagCounts;
  final List<DocPostItem> items;

  int get effectiveTotal => total ?? items.length;

  List<String> get allCategories {
    final out = <String>[];
    for (final c in [...defaultCategories, ...categoryCounts.keys]) {
      final clean = c.trim();
      if (clean.isEmpty || clean == '전체' || clean == kDocUncategorized) {
        continue;
      }
      if (!out.contains(clean)) {
        out.add(clean);
      }
    }
    out.add(kDocUncategorized);
    return out;
  }

  factory DocPostsResponse.fromJson(
    Map<String, dynamic> json, {
    bool summaryOnly = false,
  }) {
    final rawCatCounts = json['categoryCounts'];
    final catCounts = <String, int>{};
    if (rawCatCounts is Map) {
      for (final entry in rawCatCounts.entries) {
        catCounts[entry.key.toString()] = _docToInt(entry.value);
      }
    }

    final rawDefaults = json['defaultCategories'];
    final defaults = rawDefaults is List && rawDefaults.isNotEmpty
        ? rawDefaults.map((e) => e.toString()).toList()
        : kDocDefaultCategories;

    final rawTags = (json['tagCounts'] as List<dynamic>?) ?? const [];
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    final rawMonths = (json['months'] as List<dynamic>?) ?? const [];
    final parsedItems = rawItems
        .whereType<Map<String, dynamic>>()
        .map((item) => DocPostItem.fromJson(item, summaryOnly: summaryOnly))
        .toList();
    final parsedLimit = _docToInt(json['limit'], 10);
    final parsedTotal =
        json['total'] != null ? _docToInt(json['total']) : parsedItems.length;
    final parsedTotalPages = json['totalPages'] != null
        ? _docToInt(json['totalPages'], 1)
        : (parsedLimit > 0
            ? ((parsedTotal + parsedLimit - 1) ~/ parsedLimit).clamp(1, 9999)
            : 1);

    return DocPostsResponse(
      totalAll: _docToInt(json['totalAll']),
      total: parsedTotal,
      page: _docToInt(json['page'], 1).clamp(1, parsedTotalPages),
      limit: parsedLimit,
      totalPages: parsedTotalPages,
      months: rawMonths
          .whereType<Map<String, dynamic>>()
          .map(DocMonthCount.fromJson)
          .where((e) => e.month.isNotEmpty)
          .toList(),
      categoryCounts: catCounts,
      defaultCategories: defaults,
      tagCounts: rawTags
          .whereType<Map<String, dynamic>>()
          .map(DocTagCount.fromJson)
          .where((e) => e.tag.isNotEmpty)
          .toList(),
      items: parsedItems,
    );
  }
}

class DocImageUploadResult {
  const DocImageUploadResult({
    required this.id,
    required this.url,
    required this.markdown,
    required this.byteSize,
  });

  final int id;
  final String url;
  final String markdown;
  final int byteSize;

  factory DocImageUploadResult.fromJson(Map<String, dynamic> json) {
    return DocImageUploadResult(
      id: _docToInt(json['id']),
      url: (json['url'] ?? '').toString(),
      markdown: (json['markdown'] ?? '').toString(),
      byteSize: _docToInt(json['byteSize'] ?? json['byte_size']),
    );
  }
}

String formatDocDateTime(String iso) {
  if (iso.trim().isEmpty) return '';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return iso;
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$y.$m.$d $hh:$mm';
}

class DocUnfurlResult {
  const DocUnfurlResult({
    required this.url,
    required this.siteName,
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.content,
    required this.suggestedCategory,
    required this.suggestedTags,
    required this.markdown,
  });

  final String url;
  final String siteName;
  final String title;
  final String description;
  final String imageUrl;
  final String content;
  final String suggestedCategory;
  final List<String> suggestedTags;
  final String markdown;

  factory DocUnfurlResult.fromJson(Map<String, dynamic> json) {
    final rawTags = (json['suggestedTags'] as List<dynamic>?) ?? const [];
    return DocUnfurlResult(
      url: (json['url'] ?? '').toString(),
      siteName: (json['siteName'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      imageUrl: (json['imageUrl'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      suggestedCategory: (json['suggestedCategory'] ?? '독서 · 스크랩').toString(),
      suggestedTags: rawTags
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      markdown: (json['markdown'] ?? '').toString(),
    );
  }
}

final RegExp _docExternalUrlRegex = RegExp(r'https?://[^\s<>"\)]+');

/// Extracts the first external http(s) URL from a markdown body, skipping internal /api/doc/images URLs.
String? extractFirstExternalUrl(String text) {
  for (final match in _docExternalUrlRegex.allMatches(text)) {
    final raw = match.group(0)?.replaceAll(RegExp(r'[.,;!?]+$'), '').trim() ?? '';
    if (raw.isNotEmpty && !raw.contains('/api/doc/images/')) {
      return raw;
    }
  }
  return null;
}


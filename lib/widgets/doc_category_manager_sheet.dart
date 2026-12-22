import 'package:material_ui/material_ui.dart';

import '../models/doc_models.dart';
import '../services/choa_api_client.dart';
import 'common_widgets.dart';

/// Summary returned when the Doc category manager bottom sheet closes.
class DocCategoryManagerResult {
  const DocCategoryManagerResult({
    required this.mutated,
    required this.latestCategories,
    this.renamedMap = const {},
    this.deletedNames = const {},
  });

  final bool mutated;
  final List<String> latestCategories;
  final Map<String, String> renamedMap;
  final Set<String> deletedNames;

  /// Resolves an active category filter after renames/deletes performed in the sheet.
  String resolveSelectedCategory(String current) {
    if (current == '전체') return '전체';
    final remapped = renamedMap[current];
    if (remapped != null && remapped.isNotEmpty) {
      return deletedNames.contains(remapped) ? '전체' : remapped;
    }
    if (deletedNames.contains(current)) return '전체';
    return current;
  }
}

IconData docCategoryIcon(String category) {
  if (category == kDocUncategorized) {
    return Icons.inbox_outlined;
  }
  if (category.contains('투자') || category.contains('주식')) {
    return Icons.candlestick_chart_rounded;
  }
  if (category.contains('개발') || category.contains('인프라')) {
    return Icons.code_rounded;
  }
  if (category.contains('독서') || category.contains('스크랩')) {
    return Icons.auto_stories_rounded;
  }
  return Icons.sticky_note_2_outlined;
}

/// Opens a native Material 3 bottom sheet to add, rename (cascading to existing posts),
/// and delete Doc categories (moving orphaned posts to '미분류').
Future<DocCategoryManagerResult?> showDocCategoryManagerSheet(
  BuildContext context, {
  required ChoaApiClient api,
}) async {
  final docAccent = Theme.of(context).colorScheme.primary;
  final newCatCtrl = TextEditingController();
  var items = <DocCategoryItem>[];
  var loading = true;
  var busy = false;
  var mutated = false;
  String? errorText;
  String? infoText;
  final renamedMap = <String, String>{};
  final deletedNames = <String>{};

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      var initialized = false;

      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> reloadList() async {
            setSheetState(() {
              loading = true;
              errorText = null;
            });
            try {
              final list = await api.getDocCategories();
              if (!ctx.mounted) return;
              setSheetState(() {
                items = list;
                loading = false;
              });
            } on ChoaApiException catch (ex) {
              if (!ctx.mounted || ex.isUnauthorized) return;
              setSheetState(() {
                errorText = ex.message;
                loading = false;
              });
            }
          }

          if (!initialized) {
            initialized = true;
            Future.microtask(reloadList);
          }

          Future<void> handleAdd() async {
            final name = newCatCtrl.text.trim();
            if (name.isEmpty) {
              setSheetState(() {
                errorText = '추가할 카테고리 이름을 입력해 주세요.';
                infoText = null;
              });
              return;
            }
            if (name == '전체') {
              setSheetState(() {
                errorText = "'전체'는 예약어이므로 카테고리 이름으로 사용할 수 없습니다.";
                infoText = null;
              });
              return;
            }
            setSheetState(() {
              busy = true;
              errorText = null;
              infoText = null;
            });
            try {
              final created = await api.addDocCategory(name);
              newCatCtrl.clear();
              mutated = true;
              if (!ctx.mounted) return;
              setSheetState(() {
                infoText = "'${created.name}' 카테고리를 추가했습니다.";
              });
              await reloadList();
            } on ChoaApiException catch (ex) {
              if (!ctx.mounted || ex.isUnauthorized) return;
              setSheetState(() => errorText = ex.message);
            } finally {
              if (ctx.mounted) setSheetState(() => busy = false);
            }
          }

          Future<void> handleRename(DocCategoryItem cat) async {
            final editCtrl = TextEditingController(text: cat.name);
            final nextName = await showDialog<String>(
              context: ctx,
              builder: (dCtx) => AlertDialog(
                title: const Text('카테고리 이름 변경'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: editCtrl,
                      autofocus: true,
                      maxLength: 64,
                      decoration: const InputDecoration(
                        labelText: '새 카테고리 이름',
                        hintText: '예: AI · 리서치',
                      ),
                      onSubmitted: (v) => Navigator.of(dCtx).pop(v.trim()),
                    ),
                    if (cat.postCount > 0)
                      Text(
                        '이 카테고리의 글 ${cat.postCount}개도 함께 변경됩니다.',
                        style: Theme.of(dCtx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(dCtx).colorScheme.onSurfaceVariant,
                            ),
                      ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dCtx).pop(),
                    child: const Text('취소'),
                  ),
                  FilledButton(
                    onPressed: () =>
                        Navigator.of(dCtx).pop(editCtrl.text.trim()),
                    child: const Text('저장'),
                  ),
                ],
              ),
            );
            editCtrl.dispose();
            if (nextName == null ||
                nextName.isEmpty ||
                nextName == cat.name ||
                !ctx.mounted) {
              return;
            }
            setSheetState(() {
              busy = true;
              errorText = null;
              infoText = null;
            });
            try {
              final res = await api.renameDocCategory(cat.id, nextName);
              mutated = true;
              // Preserve chained renames (A -> B -> C => A -> C)
              final priorKeys = renamedMap.entries
                  .where((e) => e.value == cat.name)
                  .map((e) => e.key)
                  .toList();
              for (final k in priorKeys) {
                renamedMap[k] = res.item.name;
              }
              renamedMap[cat.name] = res.item.name;
              deletedNames.remove(res.item.name);

              if (!ctx.mounted) return;
              setSheetState(() {
                infoText = res.updatedPosts > 0
                    ? "'${cat.name}' → '${res.item.name}' 변경 완료 (글 ${res.updatedPosts}개 반영)"
                    : "'${cat.name}' → '${res.item.name}' 이름을 변경했습니다.";
              });
              await reloadList();
            } on ChoaApiException catch (ex) {
              if (!ctx.mounted || ex.isUnauthorized) return;
              setSheetState(() => errorText = ex.message);
            } finally {
              if (ctx.mounted) setSheetState(() => busy = false);
            }
          }

          Future<void> handleDelete(DocCategoryItem cat) async {
            final confirmed = await showDialog<bool>(
              context: ctx,
              builder: (dCtx) => AlertDialog(
                title: Text("'${cat.name}' 카테고리 삭제"),
                content: Text(
                  cat.postCount > 0
                      ? "이 카테고리에 속한 글 ${cat.postCount}개는 '미분류'로 자동 이동됩니다. 삭제할까요?"
                      : "'${cat.name}' 카테고리를 삭제할까요?",
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dCtx).pop(false),
                    child: const Text('취소'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                    ),
                    onPressed: () => Navigator.of(dCtx).pop(true),
                    child: const Text('삭제'),
                  ),
                ],
              ),
            );
            if (confirmed != true || !ctx.mounted) return;
            setSheetState(() {
              busy = true;
              errorText = null;
              infoText = null;
            });
            try {
              final res = await api.deleteDocCategory(cat.id);
              mutated = true;
              deletedNames.add(cat.name);
              if (!ctx.mounted) return;
              setSheetState(() {
                infoText = res.movedPosts > 0
                    ? "'${cat.name}' 삭제 완료 (글 ${res.movedPosts}개 → '${res.fallbackCategory}')"
                    : "'${cat.name}' 카테고리를 삭제했습니다.";
              });
              await reloadList();
            } on ChoaApiException catch (ex) {
              if (!ctx.mounted || ex.isUnauthorized) return;
              setSheetState(() => errorText = ex.message);
            } finally {
              if (ctx.mounted) setSheetState(() => busy = false);
            }
          }

          final theme = Theme.of(ctx);
          final cs = theme.colorScheme;
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(18, 4, 18, 16 + bottomInset),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.78,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Doc 카테고리 관리',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '닫기',
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    Text(
                      "카테고리를 추가·수정·삭제할 수 있습니다. 삭제된 카테고리의 글은 '미분류'로 자동 이동됩니다.",
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>(
                              'doc_new_category_input',
                            ),
                            controller: newCatCtrl,
                            enabled: !busy,
                            maxLength: 64,
                            decoration: const InputDecoration(
                              hintText: '새 카테고리 이름 (예: AI · 리서치)',
                              isDense: true,
                              counterText: '',
                            ),
                            onSubmitted: (_) => busy ? null : handleAdd(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const ValueKey<String>('doc_add_category_btn'),
                          onPressed: busy ? null : handleAdd,
                          child: const Text('추가'),
                        ),
                      ],
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 8),
                      StatusBanner(message: errorText!, isError: true),
                    ] else if (infoText != null) ...[
                      const SizedBox(height: 8),
                      StatusBanner(message: infoText!),
                    ],
                    const SizedBox(height: 10),
                    Flexible(
                      child: loading
                          ? const Padding(
                              padding: EdgeInsets.symmetric(vertical: 32),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: items.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 6),
                              itemBuilder: (_, idx) {
                                final cat = items[idx];
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerLow,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        docCategoryIcon(cat.name),
                                        size: 18,
                                        color: docAccent,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                cat.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme.bodyMedium
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              '${cat.postCount}개',
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                color: cs.onSurfaceVariant,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                            if (cat.isProtected) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: cs
                                                      .surfaceContainerHighest,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  '기본',
                                                  style: theme
                                                      .textTheme.labelSmall
                                                      ?.copyWith(
                                                    fontSize: 11,
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      if (!cat.isProtected) ...[
                                        IconButton(
                                          key: ValueKey<String>(
                                            'doc_cat_rename_${cat.id}',
                                          ),
                                          tooltip: '이름 변경',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: busy
                                              ? null
                                              : () => handleRename(cat),
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 19,
                                          ),
                                        ),
                                        IconButton(
                                          key: ValueKey<String>(
                                            'doc_cat_delete_${cat.id}',
                                          ),
                                          tooltip: '삭제',
                                          visualDensity: VisualDensity.compact,
                                          color: const Color(0xFFDC2626),
                                          onPressed: busy
                                              ? null
                                              : () => handleDelete(cat),
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );

  newCatCtrl.dispose();
  return DocCategoryManagerResult(
    mutated: mutated,
    latestCategories: items.map((c) => c.name).toList(),
    renamedMap: renamedMap,
    deletedNames: deletedNames,
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/memory/memory_category.dart';
import '../../../../core/memory/memory_item.dart';
import '../../../../core/memory/memory_manager.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';

/// Dedicated screen for inspecting, approving, editing, searching, and configuring
/// on-device local memories and privacy controls.
class MemoryManagerScreen extends ConsumerStatefulWidget {
  const MemoryManagerScreen({super.key});

  @override
  ConsumerState<MemoryManagerScreen> createState() =>
      _MemoryManagerScreenState();
}

class _MemoryManagerScreenState extends ConsumerState<MemoryManagerScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showAddOrEditDialog({MemoryItem? existing}) async {
    final textController = TextEditingController(text: existing?.content ?? '');
    var selectedCategory = existing?.category ?? MemoryCategory.preferences;
    var selectedScope = existing?.scope ?? MemoryScope.shared;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Add Local Memory' : 'Edit Memory'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: textController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Memory fact or preference',
                    hintText: 'e.g., User prefers concise Dart examples.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AriaSpacing.md),
                DropdownButtonFormField<MemoryCategory>(
                  initialValue: selectedCategory,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(),
                  ),
                  items: MemoryCategory.values
                      .map(
                        (cat) => DropdownMenuItem(
                          value: cat,
                          child: Text(cat.label),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() => selectedCategory = val);
                    }
                  },
                ),
                const SizedBox(height: AriaSpacing.md),
                DropdownButtonFormField<MemoryScope>(
                  initialValue: selectedScope,
                  decoration: const InputDecoration(
                    labelText: 'Mode Scope',
                    border: OutlineInputBorder(),
                  ),
                  items: MemoryScope.values
                      .map(
                        (scope) => DropdownMenuItem(
                          value: scope,
                          child: Text(scope.label),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() => selectedScope = val);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    final contentText = textController.text;
    textController.dispose();

    if (saved != true || !mounted) return;

    final notifier = ref.read(memoryManagerProvider.notifier);
    if (existing == null) {
      final outcome = await notifier.addMemoryManual(
        content: contentText,
        category: selectedCategory,
        scope: selectedScope,
      );
      if (!mounted) return;
      final message = switch (outcome) {
        AddMemoryOutcome.added => 'Memory saved locally.',
        AddMemoryOutcome.duplicateSkipped =>
          'Skipped: identical memory already exists.',
        AddMemoryOutcome.blockedSensitive =>
          'Blocked: sensitive credentials, financial, or medical info cannot be stored.',
        AddMemoryOutcome.emptyRejected => 'Memory text cannot be empty.',
      };
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } else {
      final ok = await notifier.updateMemory(
        existing.id,
        content: contentText,
        category: selectedCategory,
        scope: selectedScope,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Memory updated.'
                : 'Blocked: empty or sensitive content cannot be saved.',
          ),
        ),
      );
    }
  }

  Future<void> _confirmDeleteMemory(MemoryItem item) async {
    final confirmed = await AppConfirmDialog.show(
      context: context,
      title: 'Delete Memory?',
      content: 'Remove "${item.content}" from local memory?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (confirmed == true && mounted) {
      await ref.read(memoryManagerProvider.notifier).deleteMemory(item.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Memory deleted.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  String _formatDate(DateTime dt) {
    final month = dt.month.toString().padLeft(2, '0');
    final day = dt.day.toString().padLeft(2, '0');
    final hour = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-$month-$day $hour:$min';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final memoryState = ref.watch(memoryManagerProvider);
    final settings = memoryState.settings;
    final pending = memoryState.pendingSuggestions;
    final filtered = memoryState.filteredApprovedMemories;

    final gutter = AriaLayout.horizontalGutter(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Local Memory Manager',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      floatingActionButton: AriaTactileScale(
        child: FloatingActionButton.extended(
          onPressed: () => _showAddOrEditDialog(),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add Memory'),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: EdgeInsets.fromLTRB(gutter, AriaSpacing.md, gutter, 96),
              children: [
                // Living Intelligence On-Device Memory Summary Hero
                AppCard(
                  variant: AppCardVariant.hero,
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(AriaRadius.md),
                      border: Border.all(
                        color: colors.primary.withValues(alpha: 0.34),
                      ),
                    ),
                    child: Icon(
                      Icons.psychology_alt_rounded,
                      size: 24,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  title: 'Personal On-Device Context',
                  subtitle:
                      'Saved locally on your phone with zero cloud sync or external tracking.',
                  trailing: AppStatusBadge(
                    label: settings.memoryEnabled ? 'Active' : 'Paused',
                    type: settings.memoryEnabled
                        ? StatusType.success
                        : StatusType.offline,
                    showDot: true,
                  ),
                  child: Wrap(
                    spacing: AriaSpacing.sm,
                    runSpacing: AriaSpacing.xs,
                    children: [
                      AppStatusBadge(
                        label:
                            '${memoryState.approvedMemories.length} saved',
                        type: StatusType.localAI,
                        showDot: false,
                        icon: Icons.bookmark_outline_rounded,
                      ),
                      if (pending.isNotEmpty)
                        AppStatusBadge(
                          label: '${pending.length} pending review',
                          type: StatusType.info,
                          showDot: false,
                          icon: Icons.pending_actions_rounded,
                        ),
                      AppStatusBadge(
                        label: settings.preferredResponseLength,
                        type: StatusType.offline,
                        showDot: false,
                        icon: Icons.tune_rounded,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AriaSpacing.lg),

                // Pending Review Suggestions prioritized at the top
                if (pending.isNotEmpty) ...[
                  Row(
                    children: [
                      Text(
                        'Pending Review',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors.secondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: AriaSpacing.sm),
                      AppStatusBadge(
                        label: '${pending.length} awaiting',
                        type: StatusType.info,
                        showDot: false,
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                  ...pending.map((suggestion) {
                    final conflictTarget = suggestion.conflictWithId != null
                        ? memoryState.findById(suggestion.conflictWithId!)
                        : null;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AriaSpacing.sm),
                      child: AppCard(
                        variant: AppCardVariant.tonal,
                        borderColor: colors.secondary.withValues(alpha: 0.38),
                        title: suggestion.content,
                        subtitle: conflictTarget != null
                            ? 'Updates existing memory: "${conflictTarget.content}"\n${suggestion.category.label} • ${suggestion.scope.label}'
                            : '${suggestion.category.label} • ${suggestion.scope.label} • Confidence ${(suggestion.confidence * 100).round()}%',
                        child: Padding(
                          padding: const EdgeInsets.only(top: AriaSpacing.sm),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              AriaTactileScale(
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(
                                      AriaSpacing.minTouchTarget,
                                      AriaSpacing.minTouchTarget,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Reject'),
                                  onPressed: () {
                                    ref
                                        .read(memoryManagerProvider.notifier)
                                        .rejectSuggestion(suggestion.id);
                                  },
                                ),
                              ),
                              const SizedBox(width: AriaSpacing.sm),
                              AriaTactileScale(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(
                                      AriaSpacing.minTouchTarget,
                                      AriaSpacing.minTouchTarget,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    conflictTarget != null
                                        ? 'Update'
                                        : 'Approve',
                                  ),
                                  onPressed: () {
                                    ref
                                        .read(memoryManagerProvider.notifier)
                                        .approveSuggestion(suggestion.id);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: AriaSpacing.lg),
                ],

                // Memory & Privacy Controls Card
                AppCard(
                  variant: AppCardVariant.outlined,
                  borderColor: tokens.luminousBorder,
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(AriaRadius.md),
                    ),
                    child: Icon(
                      Icons.shield_outlined,
                      size: 20,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  title: 'Memory & Privacy Controls',
                  subtitle:
                      '100% on-device storage. Sensitive credentials, financial, and health records are blocked.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AriaSpacing.sm),
                      SwitchListTile(
                        title: const Text('Enable Local Memory'),
                        subtitle: const Text(
                          'Allow retrieving approved memories in prompts',
                        ),
                        value: settings.memoryEnabled,
                        contentPadding: EdgeInsets.zero,
                        onChanged: (val) {
                          ref
                              .read(memoryManagerProvider.notifier)
                              .updateSettings(
                                settings.copyWith(memoryEnabled: val),
                              );
                        },
                      ),
                      SwitchListTile(
                        title: const Text('Automatic Memory Suggestions'),
                        subtitle: const Text(
                          'Detect helpful facts and preferences from chats',
                        ),
                        value: settings.autoSuggestMemories,
                        contentPadding: EdgeInsets.zero,
                        onChanged: settings.memoryEnabled
                            ? (val) {
                                ref
                                    .read(memoryManagerProvider.notifier)
                                    .updateSettings(
                                      settings.copyWith(
                                        autoSuggestMemories: val,
                                      ),
                                    );
                              }
                            : null,
                      ),
                      SwitchListTile(
                        title: const Text('Require Review & Approval'),
                        subtitle: const Text(
                          'Ask before storing suggested memories permanently',
                        ),
                        value: settings.requireApproval,
                        contentPadding: EdgeInsets.zero,
                        onChanged: settings.memoryEnabled
                            ? (val) {
                                ref
                                    .read(memoryManagerProvider.notifier)
                                    .updateSettings(
                                      settings.copyWith(requireApproval: val),
                                    );
                              }
                            : null,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Visual Memory'),
                        subtitle: const Text(
                          'Suggest saving captions for personally meaningful photos (never stores raw images)',
                        ),
                        value: settings.visualMemoryEnabled,
                        onChanged: settings.memoryEnabled
                            ? (val) {
                                ref
                                    .read(memoryManagerProvider.notifier)
                                    .updateSettings(
                                      settings.copyWith(
                                        visualMemoryEnabled: val,
                                      ),
                                    );
                              }
                            : null,
                      ),
                      const SizedBox(height: AriaSpacing.md),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final lengthDropdown =
                              DropdownButtonFormField<String>(
                                initialValue: settings.preferredResponseLength,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Response Length',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'Concise',
                                    child: Text('Concise'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Balanced',
                                    child: Text('Balanced'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Detailed',
                                    child: Text('Detailed'),
                                  ),
                                ],
                                onChanged: (val) {
                                  if (val != null) {
                                    ref
                                        .read(memoryManagerProvider.notifier)
                                        .updateSettings(
                                          settings.copyWith(
                                            preferredResponseLength: val,
                                          ),
                                        );
                                  }
                                },
                              );

                          final styleDropdown = DropdownButtonFormField<String>(
                            initialValue: settings.preferredExplanationStyle,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Explanation Style',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'Simple & direct',
                                child: Text('Simple & direct'),
                              ),
                              DropdownMenuItem(
                                value: 'Clear with examples',
                                child: Text('Clear with examples'),
                              ),
                              DropdownMenuItem(
                                value: 'Deep technical',
                                child: Text('Deep technical'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                ref
                                    .read(memoryManagerProvider.notifier)
                                    .updateSettings(
                                      settings.copyWith(
                                        preferredExplanationStyle: val,
                                      ),
                                    );
                              }
                            },
                          );

                          if (constraints.maxWidth < 420) {
                            return Column(
                              children: [
                                lengthDropdown,
                                const SizedBox(height: AriaSpacing.md),
                                styleDropdown,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: lengthDropdown),
                              const SizedBox(width: AriaSpacing.md),
                              Expanded(child: styleDropdown),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: AriaSpacing.md),
                      Align(
                        alignment: Alignment.centerRight,
                        child: AriaTactileScale(
                          enabled: memoryState.items.isNotEmpty,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(
                                AriaSpacing.minTouchTarget,
                                AriaSpacing.minTouchTarget,
                              ),
                            ),
                            icon: Icon(
                              Icons.delete_sweep_outlined,
                              color: memoryState.items.isEmpty
                                  ? colors.onSurfaceVariant.withValues(
                                      alpha: 0.45,
                                    )
                                  : colors.error,
                            ),
                            label: Text(
                              'Clear All Memories',
                              style: TextStyle(
                                color: memoryState.items.isEmpty
                                    ? colors.onSurfaceVariant.withValues(
                                        alpha: 0.45,
                                      )
                                    : colors.error,
                              ),
                            ),
                            onPressed: memoryState.items.isEmpty
                                ? null
                                : () {
                                    AppConfirmDialog.show(
                                      context: context,
                                      title: 'Clear All Local Memories?',
                                      content:
                                          'This permanently deletes all saved and pending memories from this device.',
                                      confirmLabel: 'Clear All',
                                      isDestructive: true,
                                    ).then((confirmed) {
                                      if (confirmed == true) {
                                        ref
                                            .read(
                                              memoryManagerProvider.notifier,
                                            )
                                            .clearAllMemories();
                                      }
                                    });
                                  },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AriaSpacing.xl),

                // Saved Memories Header, Search & Category Filter
                Row(
                  children: [
                    Text(
                      'Saved Memories (${memoryState.approvedMemories.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    if (memoryState.selectedCategory != null ||
                        memoryState.searchQuery.isNotEmpty)
                      AriaTactileScale(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(
                              AriaSpacing.minTouchTarget,
                              AriaSpacing.minTouchTarget,
                            ),
                          ),
                          onPressed: () {
                            _searchController.clear();
                            ref
                                .read(memoryManagerProvider.notifier)
                                .setSearchQuery('');
                            ref
                                .read(memoryManagerProvider.notifier)
                                .setSelectedCategory(null);
                          },
                          child: const Text('Reset filters'),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AriaSpacing.sm),
                AriaFocusGlow(
                  focusNode: _searchFocusNode,
                  borderRadius: BorderRadius.circular(AriaRadius.lg),
                  backgroundColor: colors.surfaceContainerLow,
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    decoration: InputDecoration(
                      hintText: 'Search saved memories...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: memoryState.searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () {
                                _searchController.clear();
                                ref
                                    .read(memoryManagerProvider.notifier)
                                    .setSearchQuery('');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                    ),
                    onChanged: (val) {
                      ref
                          .read(memoryManagerProvider.notifier)
                          .setSearchQuery(val);
                    },
                  ),
                ),
                const SizedBox(height: AriaSpacing.sm),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      AriaTactileScale(
                        child: FilterChip(
                          label: const Text('All'),
                          selected: memoryState.selectedCategory == null,
                          onSelected: (_) {
                            ref
                                .read(memoryManagerProvider.notifier)
                                .setSelectedCategory(null);
                          },
                        ),
                      ),
                      const SizedBox(width: AriaSpacing.sm),
                      ...MemoryCategory.values.map((cat) {
                        return Padding(
                          padding: const EdgeInsets.only(right: AriaSpacing.sm),
                          child: AriaTactileScale(
                            child: FilterChip(
                              label: Text(cat.label),
                              selected: memoryState.selectedCategory == cat,
                              onSelected: (_) {
                                ref
                                    .read(memoryManagerProvider.notifier)
                                    .setSelectedCategory(
                                      memoryState.selectedCategory == cat
                                          ? null
                                          : cat,
                                    );
                              },
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: AriaSpacing.md),

                if (filtered.isEmpty)
                  AppEmptyState(
                    icon: Icons.psychology_alt_outlined,
                    title: memoryState.approvedMemories.isEmpty
                        ? 'No Saved Memories Yet'
                        : 'No Matching Memories',
                    subtitle: memoryState.approvedMemories.isEmpty
                        ? 'Add a memory manually or chat naturally to build personalized on-device context.'
                        : 'Try clearing your search or category filter.',
                    actionLabel: 'Add Memory',
                    onAction: () => _showAddOrEditDialog(),
                  )
                else
                  ...filtered.map((item) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AriaSpacing.sm),
                      child: AppCard(
                        variant: AppCardVariant.outlined,
                        borderColor: tokens.luminousBorder,
                        onTap: () => _showAddOrEditDialog(existing: item),
                        title: item.content,
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Memory actions',
                          onSelected: (action) {
                            if (action == 'edit') {
                              _showAddOrEditDialog(existing: item);
                            } else if (action == 'delete') {
                              _confirmDeleteMemory(item);
                            }
                          },
                          itemBuilder: (ctx) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Row(
                                children: [
                                  Icon(Icons.edit_outlined, size: 18),
                                  SizedBox(width: 8),
                                  Text('Edit'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: colors.error,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Delete',
                                    style: TextStyle(color: colors.error),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Wrap(
                              spacing: AriaSpacing.xs,
                              runSpacing: AriaSpacing.xs,
                              children: [
                                _MemoryMetaTag(
                                  label: item.category.label,
                                  bgColor: colors.primaryContainer,
                                  fgColor: colors.onPrimaryContainer,
                                ),
                                _MemoryMetaTag(
                                  label: item.scope.label,
                                  bgColor: colors.surfaceContainerHigh,
                                  fgColor: colors.onSurfaceVariant,
                                ),
                              ],
                            ),
                            const SizedBox(height: AriaSpacing.xs),
                            Text(
                              'Created: ${_formatDate(item.createdAt)} • Updated: ${_formatDate(item.updatedAt)}'
                              '${item.updateHistory.isNotEmpty ? ' (${item.updateHistory.length} edit)' : ''}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MemoryMetaTag extends StatelessWidget {
  final String label;
  final Color bgColor;
  final Color fgColor;

  const _MemoryMetaTag({
    required this.label,
    required this.bgColor,
    required this.fgColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: AriaRadius.badge,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fgColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

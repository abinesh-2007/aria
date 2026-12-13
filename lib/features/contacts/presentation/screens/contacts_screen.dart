import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../controllers/contacts_controller.dart';

/// Local preview directory for companion nodes and friends.
///
/// Removed from primary bottom navigation; real hardware pairing lives in
/// [AppConstants.routeBluetoothCompanion].
class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key});

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showAddFriendDialog() async {
    final nameCtrl = TextEditingController();
    final handleCtrl = TextEditingController();

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Add Companion or Friend'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTextField(
                controller: nameCtrl,
                labelText: 'Name',
                hintText: 'e.g. Maya or Rover 02',
              ),
              const SizedBox(height: AriaSpacing.md),
              AppTextField(
                controller: handleCtrl,
                labelText: 'Companion Handle / Node ID',
                hintText: 'e.g. @maya_bot',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isNotEmpty) {
                  ref
                      .read(contactsProvider.notifier)
                      .addMockContact(
                        nameCtrl.text.trim(),
                        handleCtrl.text.trim().isEmpty
                            ? '@companion_node'
                            : handleCtrl.text.trim(),
                      );
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Contact added to local directory.'),
                    ),
                  );
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      );
    } finally {
      nameCtrl.dispose();
      handleCtrl.dispose();
    }
  }

  void _showContactProfile(ContactItem contact) {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: contact.name,
        subtitle: contact.handle,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 34,
              backgroundColor: contact.type == ContactType.companionBot
                  ? Theme.of(ctx).colorScheme.secondaryContainer
                  : Theme.of(ctx).colorScheme.primaryContainer,
              child: Text(
                contact.avatarLetter,
                style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: contact.type == ContactType.companionBot
                      ? Theme.of(ctx).colorScheme.onSecondaryContainer
                      : Theme.of(ctx).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(height: AriaSpacing.md),
            AppStatusBadge(
              label: contact.isOnline ? 'Active' : 'Standby',
              type: contact.isOnline ? StatusType.online : StatusType.offline,
            ),
            const SizedBox(height: AriaSpacing.md),
            Text(
              contact.statusDescription,
              style: Theme.of(ctx).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AriaSpacing.lg),
            AppButton(
              label: 'Pair Real Hardware (Bluetooth)',
              icon: Icons.bluetooth_searching_rounded,
              width: double.infinity,
              variant: AppButtonVariant.secondary,
              onPressed: () {
                Navigator.pop(ctx);
                GoRouter.maybeOf(
                  context,
                )?.push(AppConstants.routeBluetoothCompanion);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final contactsState = ref.watch(contactsProvider);
    final filtered = contactsState.filteredContacts;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Contacts & Robots',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'Add Friend or Bot',
            icon: const Icon(Icons.person_add_alt_1_outlined),
            onPressed: _showAddFriendDialog,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Preview notice banner
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AriaSpacing.lg,
                AriaSpacing.sm,
                AriaSpacing.lg,
                AriaSpacing.xs,
              ),
              child: AppCard(
                variant: AppCardVariant.tonal,
                padding: const EdgeInsets.all(AriaSpacing.md),
                leading: Icon(Icons.info_outline_rounded, color: colors.primary),
                title: 'Local Directory Preview',
                subtitle:
                    'For real ARIA-Orbit hardware pairing, open Bluetooth Companion in Settings.',
              ),
            ),
            // Search Input
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.lg,
                vertical: AriaSpacing.sm,
              ),
              child: AppTextField(
                controller: _searchController,
                hintText: 'Search friends, companion robots...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(contactsProvider.notifier)
                              .setSearchQuery('');
                          setState(() {});
                        },
                      )
                    : null,
                onChanged: (val) {
                  ref.read(contactsProvider.notifier).setSearchQuery(val);
                  setState(() {});
                },
              ),
            ),
            // Horizontally scrollable Filter Chips (no overflow on narrow screens)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.lg,
                vertical: AriaSpacing.xs,
              ),
              child: Row(
                children: [
                  FilterChip(
                    label: const Text('All'),
                    selected: contactsState.selectedTab == 0,
                    onSelected: (_) =>
                        ref.read(contactsProvider.notifier).setSelectedTab(0),
                  ),
                  const SizedBox(width: AriaSpacing.sm),
                  FilterChip(
                    label: const Text('Companion Bots'),
                    selected: contactsState.selectedTab == 1,
                    onSelected: (_) =>
                        ref.read(contactsProvider.notifier).setSelectedTab(1),
                  ),
                  const SizedBox(width: AriaSpacing.sm),
                  FilterChip(
                    label: const Text('Human Friends'),
                    selected: contactsState.selectedTab == 2,
                    onSelected: (_) =>
                        ref.read(contactsProvider.notifier).setSelectedTab(2),
                  ),
                ],
              ),
            ),
            // Pending Requests Card
            if (contactsState.pendingRequests.isNotEmpty &&
                _searchController.text.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.lg,
                  vertical: AriaSpacing.sm,
                ),
                child: AppCard(
                  variant: AppCardVariant.tonal,
                  leading: Icon(
                    Icons.notifications_active_outlined,
                    color: colors.secondary,
                  ),
                  title: 'Pending Pair Request',
                  subtitle: contactsState.pendingRequests.first,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: AriaSpacing.sm,
                    runSpacing: AriaSpacing.sm,
                    children: [
                      AppButton(
                        label: 'Dismiss',
                        variant: AppButtonVariant.ghost,
                        compact: true,
                        onPressed: () {
                          ref
                              .read(contactsProvider.notifier)
                              .dismissPendingRequest(0);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Pair request dismissed.'),
                            ),
                          );
                        },
                      ),
                      AppButton(
                        label: 'Accept Pairing',
                        variant: AppButtonVariant.tonal,
                        compact: true,
                        onPressed: () {
                          ref
                              .read(contactsProvider.notifier)
                              .acceptPendingRequest(0);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Added to local preview directory.'),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            // Contact List or Empty State
            Expanded(
              child: filtered.isEmpty
                  ? AppEmptyState(
                      icon: Icons.person_search_outlined,
                      title: 'No Contacts Found',
                      subtitle:
                          'Try a different search term or add a new companion node.',
                      actionLabel: 'Add Contact',
                      onAction: _showAddFriendDialog,
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AriaSpacing.lg,
                        vertical: AriaSpacing.sm,
                      ),
                      itemBuilder: (context, index) {
                        final contact = filtered[index];
                        final isBot = contact.type == ContactType.companionBot;

                        return Padding(
                          padding: const EdgeInsets.only(
                            bottom: AriaSpacing.sm,
                          ),
                          child: AppCard(
                            onTap: () => _showContactProfile(contact),
                            leading: Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                CircleAvatar(
                                  radius: 22,
                                  backgroundColor: isBot
                                      ? colors.secondaryContainer
                                      : colors.primaryContainer,
                                  child: isBot
                                      ? Icon(
                                          Icons.smart_toy_outlined,
                                          color: colors.onSecondaryContainer,
                                          size: 22,
                                        )
                                      : Text(
                                          contact.avatarLetter,
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: colors.onPrimaryContainer,
                                          ),
                                        ),
                                ),
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: contact.isOnline
                                        ? tokens.success.color
                                        : colors.outline,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: colors.surface,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            title: contact.name,
                            subtitle:
                                '${contact.handle} • ${contact.statusDescription}',
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

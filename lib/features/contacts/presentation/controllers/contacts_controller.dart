import 'package:flutter_riverpod/flutter_riverpod.dart';

enum ContactType { human, companionBot }

class ContactItem {
  final String id;
  final String name;
  final String handle;
  final String statusDescription;
  final ContactType type;
  final bool isOnline;
  final String avatarLetter;

  const ContactItem({
    required this.id,
    required this.name,
    required this.handle,
    required this.statusDescription,
    required this.type,
    this.isOnline = true,
    required this.avatarLetter,
  });
}

class ContactsState {
  final List<ContactItem> allContacts;
  final List<String> pendingRequests;
  final String searchQuery;
  final int selectedTab; // 0: All, 1: Companion Bots, 2: Friends

  const ContactsState({
    required this.allContacts,
    required this.pendingRequests,
    this.searchQuery = '',
    this.selectedTab = 0,
  });

  List<ContactItem> get filteredContacts {
    return allContacts.where((contact) {
      final matchesQuery =
          searchQuery.isEmpty ||
          contact.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
          contact.handle.toLowerCase().contains(searchQuery.toLowerCase());

      final matchesTab = switch (selectedTab) {
        1 => contact.type == ContactType.companionBot,
        2 => contact.type == ContactType.human,
        _ => true,
      };

      return matchesQuery && matchesTab;
    }).toList();
  }

  ContactsState copyWith({
    List<ContactItem>? allContacts,
    List<String>? pendingRequests,
    String? searchQuery,
    int? selectedTab,
  }) {
    return ContactsState(
      allContacts: allContacts ?? this.allContacts,
      pendingRequests: pendingRequests ?? this.pendingRequests,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedTab: selectedTab ?? this.selectedTab,
    );
  }
}

final contactsProvider = NotifierProvider<ContactsNotifier, ContactsState>(() {
  return ContactsNotifier();
});

class ContactsNotifier extends Notifier<ContactsState> {
  @override
  ContactsState build() {
    return const ContactsState(
      allContacts: [
        ContactItem(
          id: 'c1',
          name: 'Luna Bot',
          handle: '@luna.mesh',
          statusDescription: 'Sample companion node (preview)',
          type: ContactType.companionBot,
          isOnline: true,
          avatarLetter: 'L',
        ),
        ContactItem(
          id: 'c2',
          name: 'Sarah Jenkins',
          handle: '@sarah_j',
          statusDescription: 'Sample friend entry (preview)',
          type: ContactType.human,
          isOnline: true,
          avatarLetter: 'S',
        ),
        ContactItem(
          id: 'c3',
          name: 'Kibo AI Unit 04',
          handle: '@kibo_unit4',
          statusDescription: 'Sample docked robot node (preview)',
          type: ContactType.companionBot,
          isOnline: false,
          avatarLetter: 'K',
        ),
        ContactItem(
          id: 'c4',
          name: 'Marcus Vance',
          handle: '@marcus_v',
          statusDescription: 'Sample friend entry (preview)',
          type: ContactType.human,
          isOnline: true,
          avatarLetter: 'M',
        ),
      ],
      pendingRequests: [
        'Echo Unit 09 (@echo_09) wants to establish bot-to-bot pairing',
      ],
    );
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setSelectedTab(int tab) {
    state = state.copyWith(selectedTab: tab);
  }

  void addMockContact(String name, String handle) {
    final newContact = ContactItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      handle: handle.startsWith('@') ? handle : '@$handle',
      statusDescription: 'Added to local preview directory',
      type: ContactType.human,
      isOnline: true,
      avatarLetter: name.isNotEmpty ? name[0].toUpperCase() : '?',
    );

    state = state.copyWith(allContacts: [...state.allContacts, newContact]);
  }

  /// Accepts a pending request and adds the node to the local directory.
  void acceptPendingRequest(int index) {
    if (index < 0 || index >= state.pendingRequests.length) return;
    final request = state.pendingRequests[index];
    final newPending = [...state.pendingRequests]..removeAt(index);
    final label = request.split('(').first.trim();
    final newContact = ContactItem(
      id: 'accepted_${DateTime.now().millisecondsSinceEpoch}',
      name: label.isEmpty ? 'Companion Node' : label,
      handle: '@paired_node',
      statusDescription: 'Paired local preview node',
      type: ContactType.companionBot,
      isOnline: true,
      avatarLetter: label.isNotEmpty ? label[0].toUpperCase() : 'C',
    );
    state = state.copyWith(
      pendingRequests: newPending,
      allContacts: [...state.allContacts, newContact],
    );
  }

  /// Dismisses a pending request without adding it to contacts.
  void dismissPendingRequest(int index) {
    if (index < 0 || index >= state.pendingRequests.length) return;
    final newPending = [...state.pendingRequests]..removeAt(index);
    state = state.copyWith(pendingRequests: newPending);
  }
}

/// Basic user profile model for companion personalization.
class UserProfile {
  final String id;
  final String displayName;
  final String? email;
  final String? bio;
  final String? companionNickname;
  final String companionPersonality;
  final String companionAvatar;
  final String preferredLanguage;

  const UserProfile({
    required this.id,
    required this.displayName,
    this.email,
    this.bio,
    this.companionNickname,
    this.companionPersonality = 'Cheerful',
    this.companionAvatar = 'Fox / Pet Avatar',
    this.preferredLanguage = 'English (US)',
  });

  UserProfile copyWith({
    String? id,
    String? displayName,
    String? email,
    String? bio,
    String? companionNickname,
    String? companionPersonality,
    String? companionAvatar,
    String? preferredLanguage,
  }) {
    return UserProfile(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      bio: bio ?? this.bio,
      companionNickname: companionNickname ?? this.companionNickname,
      companionPersonality: companionPersonality ?? this.companionPersonality,
      companionAvatar: companionAvatar ?? this.companionAvatar,
      preferredLanguage: preferredLanguage ?? this.preferredLanguage,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'displayName': displayName,
      'email': email,
      'bio': bio,
      'companionNickname': companionNickname,
      'companionPersonality': companionPersonality,
      'companionAvatar': companionAvatar,
      'preferredLanguage': preferredLanguage,
    };
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawName = (json['displayName'] as String?)?.trim();
    return UserProfile(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : 'usr_1',
      displayName: (rawName != null && rawName.isNotEmpty) ? rawName : 'User',
      email: (json['email'] as String?)?.trim(),
      bio: (json['bio'] as String?)?.trim(),
      companionNickname: (json['companionNickname'] as String?)?.trim(),
      companionPersonality:
          (json['companionPersonality'] as String?)?.trim().isNotEmpty == true
          ? (json['companionPersonality'] as String).trim()
          : 'Cheerful',
      companionAvatar:
          (json['companionAvatar'] as String?)?.trim().isNotEmpty == true
          ? (json['companionAvatar'] as String).trim()
          : 'Fox / Pet Avatar',
      preferredLanguage:
          (json['preferredLanguage'] as String?)?.trim().isNotEmpty == true
          ? (json['preferredLanguage'] as String).trim()
          : 'English (US)',
    );
  }
}

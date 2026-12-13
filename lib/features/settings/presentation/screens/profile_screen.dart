import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/design_system.dart';
import '../../../../shared/models/user_profile.dart';
import '../../../../shared/providers/shared_providers.dart';
import '../../../../shared/widgets/shared_widgets.dart';

/// User Profile screen with editable personal information persisted locally.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late TextEditingController _nameController;
  late TextEditingController _emailController;
  late TextEditingController _companionNameController;
  late TextEditingController _bioController;
  String? _nameError;
  String? _emailError;
  bool _hasUnsavedChanges = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(currentUserProvider);
    _nameController = TextEditingController(text: profile?.displayName ?? '');
    _emailController = TextEditingController(text: profile?.email ?? '');
    _companionNameController = TextEditingController(
      text: profile?.companionNickname ?? 'Aria',
    );
    _bioController = TextEditingController(text: profile?.bio ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _companionNameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (!_hasUnsavedChanges) {
      setState(() => _hasUnsavedChanges = true);
    } else {
      setState(() {});
    }
  }

  void _saveProfile() {
    FocusScope.of(context).unfocus();
    final trimmedName = _nameController.text.trim();
    final trimmedEmail = _emailController.text.trim();

    String? nextNameError;
    String? nextEmailError;
    if (trimmedName.isEmpty) {
      nextNameError = 'Please enter your display name.';
    }
    if (trimmedEmail.isNotEmpty &&
        (!trimmedEmail.contains('@') || !trimmedEmail.contains('.'))) {
      nextEmailError = 'Enter a valid email address or leave it blank.';
    }
    if (nextNameError != null || nextEmailError != null) {
      setState(() {
        _nameError = nextNameError;
        _emailError = nextEmailError;
      });
      return;
    }

    final existing = ref.read(currentUserProvider);
    final trimmedCompanion = _companionNameController.text.trim();
    final trimmedBio = _bioController.text.trim();

    final base = existing ?? UserProfile(id: 'usr_1', displayName: trimmedName);
    final updated = base.copyWith(
      displayName: trimmedName,
      email: trimmedEmail.isEmpty ? '' : trimmedEmail,
      companionNickname: trimmedCompanion.isEmpty ? 'Aria' : trimmedCompanion,
      bio: trimmedBio,
    );

    ref.read(currentUserProvider.notifier).updateProfile(updated);
    setState(() {
      _nameError = null;
      _emailError = null;
      _hasUnsavedChanges = false;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Profile saved on this device.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final currentProfile = ref.watch(currentUserProvider);
    final displayText = _nameController.text.trim();
    final avatarInitial = displayText.isNotEmpty
        ? displayText[0].toUpperCase()
        : 'U';

    return Scaffold(
      appBar: AppBar(title: const Text('Your Profile')),
      body: AriaSafeContent(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: AriaSpacing.lg),
          children: [
            // Living Intelligence Identity Hero Card
            AppCard(
              variant: AppCardVariant.hero,
              child: Column(
                children: [
                  ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            tokens.corePrimary,
                            tokens.coreSecondary,
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: tokens.coreGlow.withValues(alpha: 0.28),
                            blurRadius: 16,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: CircleAvatar(
                        radius: 40,
                        backgroundColor: colors.primaryContainer,
                        child: Text(
                          avatarInitial,
                          style: theme.textTheme.headlineLarge?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AriaSpacing.md),
                  Text(
                    displayText.isEmpty ? 'Local Profile' : displayText,
                    textAlign: TextAlign.center,
                    textHeightBehavior:
                        AriaTypography.multilingualHeightBehavior,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AriaSpacing.xs),
                  Wrap(
                    spacing: AriaSpacing.sm,
                    runSpacing: AriaSpacing.xs,
                    alignment: WrapAlignment.center,
                    children: [
                      const AppStatusBadge(
                        label: 'Stored Privately On-Device',
                        type: StatusType.success,
                        icon: Icons.shield_outlined,
                      ),
                      if (_hasUnsavedChanges)
                        const AppStatusBadge(
                          label: 'Unsaved Changes',
                          type: StatusType.warning,
                          showDot: false,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AriaSpacing.lg),

            AppCard(
              title: 'Personal Information',
              subtitle:
                  'Helps ARIA address you naturally while preserving your persona and language settings',
              child: Column(
                children: [
                  AppTextField(
                    controller: _nameController,
                    labelText: 'Display Name',
                    hintText: 'How ARIA should address you',
                    errorText: _nameError,
                    prefixIcon: const Icon(Icons.person_outline_rounded),
                    onChanged: (_) {
                      if (_nameError != null) {
                        setState(() {
                          _nameError = null;
                          _hasUnsavedChanges = true;
                        });
                      } else {
                        _markDirty();
                      }
                    },
                  ),
                  const SizedBox(height: AriaSpacing.md),
                  AppTextField(
                    controller: _emailController,
                    labelText: 'Email (Optional)',
                    hintText: 'you@example.com',
                    errorText: _emailError,
                    keyboardType: TextInputType.emailAddress,
                    prefixIcon: const Icon(Icons.email_outlined),
                    onChanged: (_) {
                      if (_emailError != null) {
                        setState(() {
                          _emailError = null;
                          _hasUnsavedChanges = true;
                        });
                      } else {
                        _markDirty();
                      }
                    },
                  ),
                  const SizedBox(height: AriaSpacing.md),
                  AppTextField(
                    controller: _companionNameController,
                    labelText: 'Companion Name',
                    hintText: 'Aria',
                    prefixIcon: const Icon(Icons.auto_awesome_outlined),
                    onChanged: (_) => _markDirty(),
                  ),
                  const SizedBox(height: AriaSpacing.md),
                  AppTextField(
                    controller: _bioController,
                    labelText: 'Personal Bio & Notes (Optional)',
                    hintText: 'Interests, preferences, or helpful context',
                    prefixIcon: const Icon(Icons.notes_rounded),
                    maxLines: 3,
                    onChanged: (_) => _markDirty(),
                  ),
                ],
              ),
            ),
            if (currentProfile != null) ...[
              const SizedBox(height: AriaSpacing.md),
              AppCard(
                variant: AppCardVariant.tonal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.lg,
                  vertical: AriaSpacing.md,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 18,
                      color: colors.primary,
                    ),
                    const SizedBox(width: AriaSpacing.sm),
                    Expanded(
                      child: Text(
                        'Persona (${currentProfile.companionPersonality}) and language (${currentProfile.preferredLanguage}) are preserved when saving.',
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AriaSpacing.xl),

            AppButton(
              label: 'Save Profile Changes',
              icon: Icons.check_rounded,
              onPressed: _saveProfile,
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/design_system.dart';
import '../../domain/sentient_catalog.dart';
import '../controllers/companion_controller.dart';
import '../widgets/sentient_circular_preview.dart';

class SentientExpressionStudioScreen extends ConsumerStatefulWidget {
  const SentientExpressionStudioScreen({super.key});

  @override
  ConsumerState<SentientExpressionStudioScreen> createState() =>
      _SentientExpressionStudioScreenState();
}

class _SentientExpressionStudioScreenState
    extends ConsumerState<SentientExpressionStudioScreen> {
  String _searchQuery = '';
  String _selectedCategory = 'All';
  final Set<String> _favorites = {'neutral', 'happy', 'love', 'curious', 'thinking'};

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(companionControllerProvider);
    final controller = ref.read(companionControllerProvider.notifier);

    final filtered = kSentientExpressions.where((e) {
      final matchesCat =
          _selectedCategory == 'All' || e.category == _selectedCategory;
      final q = _searchQuery.trim().toLowerCase();
      final matchesQuery = q.isEmpty ||
          e.name.toLowerCase().contains(q) ||
          e.id.toLowerCase().contains(q);
      return matchesCat && matchesQuery;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('ARIA SENTIENT Studio'),
        actions: [
          IconButton(
            tooltip: 'Reset to Neutral',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => controller.sendExpression('neutral'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AriaSpacing.lg),
        children: [
          Center(child: SentientCircularPreview(state: state, size: 176)),
          const SizedBox(height: AriaSpacing.lg),

          // Theme & Concept Selectors
          Text('Visual Theme', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AriaSpacing.sm),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kSentientThemes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final th = kSentientThemes[idx];
                final selected = state.themeId == th.id;
                return ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: th.primary, radius: 8),
                  label: Text(th.name),
                  selected: selected,
                  onSelected: (_) => controller.setTheme(th.id),
                );
              },
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          Text('Character Concept', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AriaSpacing.sm),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kSentientConcepts.map((c) {
              return ChoiceChip(
                label: Text(c.name),
                selected: state.conceptId == c.id,
                onSelected: (_) => controller.setConcept(c.id),
              );
            }).toList(),
          ),
          const SizedBox(height: AriaSpacing.md),

          // Intensity, Halo, Brightness
          Card(
            color: context.ariaColors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(AriaSpacing.md),
              child: Column(
                children: [
                  _SliderRow(
                    label: 'Expression Intensity (${state.expressionIntensity}%)',
                    value: state.expressionIntensity.toDouble(),
                    min: 10,
                    max: 125,
                    onChanged: (v) => controller.sendExpressionWithIntensity(
                      state.currentExpression,
                      v.round(),
                    ),
                  ),
                  _SliderRow(
                    label: 'Perimeter Halo (${state.haloIntensity}%)',
                    value: state.haloIntensity.toDouble(),
                    min: 0,
                    max: 100,
                    onChanged: (v) => controller.setHaloIntensity(v.round()),
                  ),
                  _SliderRow(
                    label: 'Display Brightness (${state.brightnessPct}%)',
                    value: state.brightnessPct.toDouble(),
                    min: 5,
                    max: 100,
                    onChanged: (v) => controller.setBrightness(v.round()),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Reduced Motion'),
                    value: state.reducedMotion,
                    onChanged: controller.setReducedMotion,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          // Signature Cinematic Sequences
          Text('Signature Sequences (13)', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AriaSpacing.sm),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kSentientSequences.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final seq = kSentientSequences[idx];
                return ActionChip(
                  avatar: const Icon(Icons.movie_filter_outlined, size: 16),
                  label: Text(seq.name),
                  onPressed: () => controller.playSequence(seq.id),
                );
              },
            ),
          ),
          const SizedBox(height: AriaSpacing.lg),

          // Expression Library Search & Category Filter
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search all 76 SENTIENT expressions...',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
          const SizedBox(height: AriaSpacing.sm),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kSentientCategories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, idx) {
                final cat = kSentientCategories[idx];
                return ChoiceChip(
                  label: Text(cat),
                  selected: _selectedCategory == cat,
                  onSelected: (_) => setState(() => _selectedCategory = cat),
                );
              },
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          // 76-Expression Grid
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: filtered.map((expr) {
              final active = state.currentExpression == expr.id;
              final fav = _favorites.contains(expr.id);
              return InputChip(
                selected: active,
                avatar: Icon(
                  fav ? Icons.star_rounded : Icons.face_retouching_natural,
                  size: 16,
                ),
                label: Text(expr.name),
                onPressed: () => controller.sendExpressionWithIntensity(
                  expr.id,
                  state.expressionIntensity,
                ),
                onDeleted: () {
                  setState(() {
                    if (fav) {
                      _favorites.remove(expr.id);
                    } else {
                      _favorites.add(expr.id);
                    }
                  });
                },
                deleteIcon: Icon(fav ? Icons.star : Icons.star_border, size: 16),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/geomaster_theme.dart';

/// Framed panel per style guide §5.8: navy fill, inset ring, solid drop (no blur).
class GeoCard extends StatelessWidget {
  const GeoCard({super.key, required this.child, this.onTap, this.highlighted = false, this.muted = false, this.semanticLabel});
  final Widget child;
  final VoidCallback? onTap;
  final bool highlighted;

  /// Greyed-out (locked) look; content stays readable (contrast >= 4.5:1 on text).
  final bool muted;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final g = context.geo;
    final card = Container(
      decoration: BoxDecoration(
        color: muted ? g.background : g.surface,
        borderRadius: BorderRadius.circular(GeoRadii.xl),
        border: Border.all(color: highlighted ? g.accent : g.line, width: highlighted ? 2.5 : 2),
        boxShadow: [BoxShadow(color: g.background, offset: const Offset(0, 5))],
      ),
      padding: const EdgeInsets.all(GeoSpace.s16),
      // Own Material so nested ListTile/ExpansionTile ink and backgrounds paint above the card fill.
      child: Material(type: MaterialType.transparency, child: child),
    );
    final tappable = onTap == null
        ? card
        : Material(
            type: MaterialType.transparency,
            child: InkWell(borderRadius: BorderRadius.circular(GeoRadii.xl), onTap: onTap, child: card),
          );
    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: ConstrainedBox(constraints: const BoxConstraints(minHeight: GeoSpace.minTouch), child: tappable),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: GeoSpace.s20, bottom: GeoSpace.s10),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelSmall))),
          ?trailing,
        ]),
      );
}

/// Status chip that never relies on colour alone: icon + word (style guide §0 rule 4).
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: GeoSpace.s10, vertical: GeoSpace.s4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(GeoRadii.pill),
          border: Border.all(color: color, width: 1.5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: GeoSpace.s4),
          Flexible(child: Text(label.toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color))),
        ]),
      );
}

/// Visible label for placeholder or draft data (style guide §0 rule 10).
class PreviewBanner extends StatelessWidget {
  const PreviewBanner(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final g = context.geo;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: GeoSpace.s12),
      padding: const EdgeInsets.all(GeoSpace.s12),
      decoration: BoxDecoration(
        color: g.background,
        borderRadius: BorderRadius.circular(GeoRadii.md),
        border: Border.all(color: g.reward, width: 1.5),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded, color: g.reward, size: 20),
        const SizedBox(width: GeoSpace.s8),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: g.textPrimary))),
      ]),
    );
  }
}

/// Standard page scaffold: safe area, side gutter, scrolling body.
class GeoPage extends StatelessWidget {
  const GeoPage({super.key, required this.title, required this.children, this.showBack = false});
  final String title;
  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: context.geo.background,
        automaticallyImplyLeading: showBack,
        scrolledUnderElevation: 0,
        title: Text(title.toUpperCase(), style: Theme.of(context).textTheme.titleLarge),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeoSpace.marginDark, GeoSpace.s8, GeoSpace.marginDark, GeoSpace.s24),
          children: children,
        ),
      ),
    );
  }
}

/// Renders an async provider value with loading and error states.
class AsyncBody<T> extends ConsumerWidget {
  const AsyncBody({super.key, required this.value, required this.builder});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => value.when(
        data: builder,
        loading: () => const Padding(padding: EdgeInsets.all(GeoSpace.s24), child: Center(child: CircularProgressIndicator())),
        error: (e, _) => PreviewBanner('Could not load data: $e'),
      );
}

String twoDigits(int n) => n.toString().padLeft(2, '0');

/// "00:00 UTC (01:00 your time)": daily resets always state UTC (style guide §8).
String resetLabel(DateTime resetsAtUtc) {
  final local = resetsAtUtc.toLocal();
  return 'Resets 00:00 UTC (${twoDigits(local.hour)}:${twoDigits(local.minute)} your time)';
}

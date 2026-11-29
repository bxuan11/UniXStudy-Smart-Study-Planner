import 'package:flutter/material.dart';

/// UniXStudy shared visual design system.
/// UI only: no authentication, database or business logic.
abstract final class UniXStudyUI {
  static const primary = Color(0xFF3157C7);
  static const navy = Color(0xFF263E80);
  static const background = Color(0xFFF5F7FC);
  static const card = Colors.white;
  static const text = Color(0xFF1D2939);
  static const muted = Color(0xFF667085);
  static const border = Color(0xFFE1E6F0);

  static const success = Color(0xFF229B59);
  static const warning = Color(0xFFD48A20);
  static const danger = Color(0xFFD84C4C);
  static const processing = Color(0xFF8554CB);

  static const radius = 16.0;
  static const pagePadding = 18.0;
  static const sectionSpacing = 20.0;

  static const headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF182D68), Color(0xFF3157C7), Color(0xFF4469EB)],
  );
}

/// Shared white content card.
class UniCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? background;

  const UniCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.background,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: background ?? Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(UniXStudyUI.radius),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: child,
    );
  }
}

/// Shared title row with an optional action.
class UniSectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const UniSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

/// Small statistic tile for dashboard headers.
class UniMetricCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;

  const UniMetricCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            label,
            maxLines: 2,
            style: const TextStyle(color: Color(0xFFE2E9FF), fontSize: 10),
          ),
        ],
      ),
    );
  }
}

/// Consistent session/risk colour mapping.
Color uniStatusColor(String status) {
  switch (status.toLowerCase()) {
    case 'completed':
    case 'low':
      return UniXStudyUI.success;
    case 'missed':
    case 'high':
      return UniXStudyUI.danger;
    case 'processing':
      return UniXStudyUI.processing;
    case 'rescheduled':
    case 'medium':
      return UniXStudyUI.warning;
    default:
      return UniXStudyUI.primary;
  }
}

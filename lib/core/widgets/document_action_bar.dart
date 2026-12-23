import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// One button in a [DocumentActionBar].
class DocumentAction {
  const DocumentAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.style = DocumentActionStyle.outline,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final DocumentActionStyle style;
}

enum DocumentActionStyle { outline, whatsapp, primary }

/// Sticky bottom bar of equal-width icon+label buttons (Print / WhatsApp / Save PDF).
class DocumentActionBar extends StatelessWidget {
  const DocumentActionBar({
    required this.actions,
    this.busy = false,
    super.key,
  });

  final List<DocumentAction> actions;

  /// Disables every button while an export is running.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + bottomPad),
      child: Row(
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: _Button(action: actions[i], busy: busy),
            ),
          ],
        ],
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({required this.action, required this.busy});

  final DocumentAction action;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (action.style) {
      DocumentActionStyle.primary => (AppColors.navy, AppColors.surface),
      DocumentActionStyle.whatsapp => (
        StatusColors.whatsapp.color,
        AppColors.surface,
      ),
      DocumentActionStyle.outline => (AppColors.surface, AppColors.navy),
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: busy ? null : action.onTap,
        child: Container(
          height: 54,
          decoration: action.style == DocumentActionStyle.outline
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.hairline, width: 1.5),
                )
              : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(action.icon, size: 20, color: fg),
              const SizedBox(height: 3),
              // Scales long labels (e.g. Nepali) down to fit rather than cutting them off.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    action.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

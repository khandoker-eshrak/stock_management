import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/models/kitchen_models.dart';

class SyncStatusPill extends StatelessWidget {
  final SyncStatusInfo info;
  final VoidCallback onTap;

  const SyncStatusPill({super.key, required this.info, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final IconData icon;
    final String label;

    switch (info.phase) {
      case SyncPhase.localOnly:
        bg = AppTheme.surfaceMuted;
        fg = AppTheme.textSecondary;
        icon = Icons.smartphone_rounded;
        label = 'Local';
        break;
      case SyncPhase.synced:
        bg = AppTheme.profitSoft;
        fg = AppTheme.profit;
        icon = Icons.cloud_done_rounded;
        label = 'Live';
        break;
      case SyncPhase.syncing:
        bg = AppTheme.infoSoft;
        fg = AppTheme.info;
        icon = Icons.sync_rounded;
        label = info.pendingCount > 0 ? 'Sync (${info.pendingCount})' : 'Sync';
        break;
      case SyncPhase.offline:
        bg = AppTheme.warningSoft;
        fg = AppTheme.warning;
        icon = Icons.cloud_off_rounded;
        label = info.pendingCount > 0 ? 'Off · ${info.pendingCount}' : 'Offline';
        break;
      case SyncPhase.error:
        bg = AppTheme.dangerSoft;
        fg = AppTheme.danger;
        icon = Icons.sync_problem_rounded;
        label = 'Retry';
        break;
    }

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: AppTheme.tabularNumber.copyWith(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

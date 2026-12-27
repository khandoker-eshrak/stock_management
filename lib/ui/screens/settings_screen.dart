import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/dates.dart';
import '../../core/theme.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/kitchen_repository.dart';
import '../../data/services/export_service.dart';
import '../../data/services/prefs_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _editName() async {
    final prefs = context.read<PrefsService>();
    final ctrl = TextEditingController(text: prefs.userName ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update Display Name'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    await context.read<KitchenRepository>().updateUserDisplayName(name);
    setState(() {});
  }

  Future<void> _addCategory() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Category'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'e.g. Drinks'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    await context.read<KitchenRepository>().addCategory(name);
    _toast('Added category "$name".');
  }

  Future<void> _editCategory(Category category) async {
    final ctrl = TextEditingController(text: category.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Category'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Category Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (newName == null ||
        newName.isEmpty ||
        newName == category.name ||
        !mounted) {
      return;
    }
    await context.read<KitchenRepository>().renameCategory(category.id, newName);
    _toast('Renamed "${category.name}" to "$newName".');
  }

  Future<void> _deleteCategory(Category category, List<Category> allCats) async {
    final repo = context.read<KitchenRepository>();
    final usedCount = await repo.categoryUsageCount(category.id);
    if (!mounted) return;

    final otherCats = allCats.where((c) => c.id != category.id).toList();
    String? targetCatId; // null => Uncategorized

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('Delete "${category.name}"?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                usedCount == 0
                    ? 'No active products use this category.'
                    : '$usedCount active product${usedCount == 1 ? '' : 's'} use "${category.name}". Choose where to move them:',
              ),
              if (usedCount > 0) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: targetCatId,
                  decoration: const InputDecoration(
                    labelText: 'Move products to',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Uncategorized'),
                    ),
                    ...otherCats.map(
                      (c) => DropdownMenuItem<String?>(
                        value: c.id,
                        child: Text(c.name),
                      ),
                    ),
                  ],
                  onChanged: (v) => setState(() => targetCatId = v),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    await repo.deleteCategoryWithReassign(
      category.id,
      reassignToCategoryId: targetCatId,
    );
    _toast('Deleted category "${category.name}".');
  }

  Future<void> _exportBackup() async {
    final repo = context.read<KitchenRepository>();
    final data = await repo.buildFullBackupJson();
    await ExportService.shareJsonBackup(
      payload: data,
      filename: 'paprys_kitchen_backup_${FairDates.businessDate()}.json',
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.read<PrefsService>();
    final repo = context.read<KitchenRepository>();

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Local Business Info
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'This Device',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.storefront_rounded,
                      color: AppTheme.primary,
                    ),
                    title: Text(prefs.workspaceName ?? AppConstants.appName),
                    subtitle: Text(
                      '${prefs.userName ?? 'Owner'} · Offline local storage',
                    ),
                    trailing: TextButton(
                      onPressed: _editName,
                      child: const Text('Edit'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Categories Manager (Add / Edit / Delete)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Categories',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      TextButton.icon(
                        onPressed: _addCategory,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                  const Text(
                    'Tap the edit or delete icon to rename or remove any category.',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder<List<Category>>(
                    stream: repo.watchCategories(),
                    builder: (context, snap) {
                      final cats = snap.data ?? const [];
                      if (cats.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'No categories yet. Tap "+ Add" to create one.',
                            style: TextStyle(color: AppTheme.textSecondary),
                          ),
                        );
                      }
                      return Column(
                        children: cats
                            .map(
                              (c) => Column(
                                children: [
                                  const Divider(height: 1),
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    leading: const Icon(
                                      Icons.label_outline_rounded,
                                      color: AppTheme.primaryDark,
                                      size: 20,
                                    ),
                                    title: Text(
                                      c.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Edit ${c.name}',
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 20,
                                            color: AppTheme.textSecondary,
                                          ),
                                          onPressed: () => _editCategory(c),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete ${c.name}',
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 20,
                                            color: AppTheme.danger,
                                          ),
                                          onPressed: () => _deleteCategory(c, cats),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Data & Backup
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.backup_outlined,
                    color: AppTheme.primary,
                  ),
                  title: const Text('Export Full JSON Backup'),
                  subtitle: const Text(
                    'Save products, sales, stock log & expenses',
                  ),
                  onTap: _exportBackup,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.fastfood_outlined,
                    color: AppTheme.primary,
                  ),
                  title: const Text('Add Sample Products'),
                  subtitle: const Text('Adds demo Cake, Achar & Fried Items'),
                  onTap: () async {
                    await repo.seedSampleFairProducts();
                    _toast('Added sample Cake, Achar & Fried Items!');
                  },
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text("Papry's Kitchen v${AppConstants.appVersion}"),
                  subtitle: Text(
                    'Currency: Bangladeshi Taka (৳ BDT) · Offline local Drift DB',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

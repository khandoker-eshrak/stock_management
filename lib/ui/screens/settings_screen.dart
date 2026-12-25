import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/dates.dart';
import '../../core/theme.dart';
import '../../data/database/app_database.dart';
import '../../data/models/kitchen_models.dart';
import '../../data/repositories/kitchen_repository.dart';
import '../../data/services/export_service.dart';
import '../../data/services/prefs_service.dart';
import '../../data/sync/supabase_sync_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _urlCtrl = TextEditingController();
  final _anonCtrl = TextEditingController();
  final _joinCtrl = TextEditingController();
  bool _cloudBusy = false;

  @override
  void initState() {
    super.initState();
    final prefs = context.read<PrefsService>();
    _urlCtrl.text = prefs.supabaseUrl;
    _anonCtrl.text = prefs.supabaseAnonKey;
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _anonCtrl.dispose();
    _joinCtrl.dispose();
    super.dispose();
  }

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
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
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

  Future<void> _connectAndCreate() async {
    if (_urlCtrl.text.trim().isEmpty || _anonCtrl.text.trim().isEmpty) {
      _toast('Enter both Supabase Project URL and Anon Key.');
      return;
    }
    setState(() => _cloudBusy = true);
    try {
      await context.read<SupabaseSyncService>().connectAndCreateWorkspace(
            url: _urlCtrl.text,
            anonKey: _anonCtrl.text,
          );
      _toast('Connected! Share your Join Code with your team.');
    } catch (e) {
      _toast('Cloud connect failed: $e');
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  Future<void> _joinWorkspace() async {
    if (_urlCtrl.text.trim().isEmpty ||
        _anonCtrl.text.trim().isEmpty ||
        _joinCtrl.text.trim().isEmpty) {
      _toast('Enter Supabase URL, Anon Key, and Team Join Code.');
      return;
    }
    setState(() => _cloudBusy = true);
    try {
      final prefs = context.read<PrefsService>();
      await context.read<SupabaseSyncService>().connectAndJoinWorkspace(
            url: _urlCtrl.text,
            anonKey: _anonCtrl.text,
            joinCode: _joinCtrl.text,
            displayName: prefs.userName ?? 'Teammate',
          );
      _joinCtrl.clear();
      _toast('Joined team workspace & pulled latest data!');
    } catch (e) {
      _toast('Join failed: $e');
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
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
          decoration: const InputDecoration(hintText: 'e.g. Sandwiches'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    await context.read<KitchenRepository>().addCategory(name);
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
    final sync = context.watch<SupabaseSyncService>();
    final info = sync.status;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings & Team Sync')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Workspace & Team Code
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Team Workspace',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.storefront_rounded, color: AppTheme.primary),
                    title: Text(prefs.workspaceName ?? AppConstants.appName),
                    subtitle: Text('Signed in as ${prefs.userName ?? 'Owner'} (${prefs.userRole})'),
                    trailing: TextButton(onPressed: _editName, child: const Text('Edit')),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Text('Join Code: ', style: TextStyle(color: AppTheme.textSecondary)),
                        Text(
                          prefs.joinCode ?? '------',
                          style: AppTheme.tabularNumber.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Copy Join Code',
                          icon: const Icon(Icons.copy_rounded, size: 20),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: prefs.joinCode ?? ''));
                            _toast('Join code copied!');
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Supabase Cloud Sync
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Multi-Device Cloud Sync',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        info.message ?? '',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: info.phase == SyncPhase.synced
                              ? AppTheme.profit
                              : info.phase == SyncPhase.error
                                  ? AppTheme.danger
                                  : AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Paste your Supabase project URL & Anon Key (after running supabase/schema.sql) to sync stock, sales, expenses, and photos live across team phones.',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _urlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Supabase URL',
                      hintText: 'https://xxxx.supabase.co',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _anonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Supabase Anon Key',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (!prefs.hasSupabaseConfig) ...[
                    FilledButton.icon(
                      onPressed: _cloudBusy ? null : _connectAndCreate,
                      icon: const Icon(Icons.cloud_upload_rounded),
                      label: Text(_cloudBusy
                          ? 'Connecting...'
                          : 'Connect & Sync This Workspace'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _joinCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Or Join Code',
                              hintText: 'PK8X2M',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: _cloudBusy ? null : _joinWorkspace,
                          child: const Text('Join Team'),
                        ),
                      ],
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _cloudBusy ? null : () => sync.syncNow(),
                            icon: const Icon(Icons.sync_rounded),
                            label: const Text('Sync Now'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () => sync.disconnectCloud(),
                          child: const Text('Disconnect'),
                        ),
                      ],
                    ),
                  ],
                  StreamBuilder<List<SyncOutboxData>>(
                    stream: repo.watchOutbox(),
                    builder: (context, snap) {
                      final queue = snap.data ?? const [];
                      if (queue.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppTheme.warningSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${queue.length} queued offline change(s) waiting to sync'
                            '${queue.any((q) => q.lastError != null) ? ' (some had errors — tap Sync Now).' : '.'}',
                            style: const TextStyle(fontSize: 12, color: AppTheme.warning),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Categories Manager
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
                  StreamBuilder<List<Category>>(
                    stream: repo.watchCategories(),
                    builder: (context, snap) {
                      final cats = snap.data ?? const [];
                      return Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: cats
                            .map(
                              (c) => InputChip(
                                label: Text(c.name),
                                onDeleted: () async {
                                  final deleted =
                                      await repo.deleteCategoryIfUnused(c.id);
                                  if (!deleted) {
                                    _toast(
                                      '"${c.name}" has active products. Reassign them first.',
                                    );
                                  }
                                },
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
                  leading: const Icon(Icons.backup_outlined, color: AppTheme.primary),
                  title: const Text('Export Full JSON Backup'),
                  subtitle: const Text('Save products, sales, stock log & expenses'),
                  onTap: _exportBackup,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.fastfood_outlined, color: AppTheme.primary),
                  title: const Text('Add Sample Fair Products'),
                  subtitle: const Text('Adds 6 homemade food demo items'),
                  onTap: () async {
                    await repo.seedSampleFairProducts();
                    _toast('Added 6 sample fair products!');
                  },
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text("Papry's Kitchen v${AppConstants.appVersion}"),
                  subtitle: Text('Currency: Bangladeshi Taka (৳ BDT) · Local-first Drift DB'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/repositories/kitchen_repository.dart';
import '../../data/services/prefs_service.dart';
import '../../data/sync/supabase_sync_service.dart';
import '../widgets/brand_mark.dart';

class OnboardingScreen extends StatefulWidget {
  final VoidCallback onFinished;

  const OnboardingScreen({super.key, required this.onFinished});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _nameCtrl = TextEditingController(text: 'Papry');
  final _workspaceCtrl = TextEditingController(text: AppConstants.appName);
  final _urlCtrl = TextEditingController();
  final _anonCtrl = TextEditingController();
  final _joinCodeCtrl = TextEditingController();

  bool _joinMode = false;
  bool _loadDemo = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _urlCtrl.text = PrefsService.envSupabaseUrl;
    _anonCtrl.text = PrefsService.envSupabaseAnonKey;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _workspaceCtrl.dispose();
    _urlCtrl.dispose();
    _anonCtrl.dispose();
    _joinCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitLocal() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = context.read<KitchenRepository>();
      await repo.setupLocalWorkspace(
        workspaceName: _workspaceCtrl.text,
        displayName: _nameCtrl.text,
        loadDemoData: _loadDemo,
      );
      if (mounted) widget.onFinished();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitJoinTeam() async {
    if (_urlCtrl.text.trim().isEmpty ||
        _anonCtrl.text.trim().isEmpty ||
        _joinCodeCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Enter Supabase URL, Anon Key, and Team Join Code.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sync = context.read<SupabaseSyncService>();
      await sync.connectAndJoinWorkspace(
        url: _urlCtrl.text,
        anonKey: _anonCtrl.text,
        joinCode: _joinCodeCtrl.text,
        displayName: _nameCtrl.text,
      );
      if (mounted) widget.onFinished();
    } catch (e) {
      setState(() => _error = 'Could not join workspace: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              const Row(
                children: [
                  BrandMark(size: 52),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppConstants.appName,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          AppConstants.appSubtitle,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.storefront_rounded),
                    label: Text('New Stall / Owner'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.groups_rounded),
                    label: Text('Join Team'),
                  ),
                ],
                selected: {_joinMode},
                onSelectionChanged: (sel) => setState(() {
                  _joinMode = sel.first;
                  _error = null;
                }),
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Your Name',
                          hintText: 'e.g. Papry / Rifat',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (!_joinMode) ...[
                        TextField(
                          controller: _workspaceCtrl,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Kitchen / Fair Stall Name',
                            prefixIcon: Icon(Icons.store_outlined),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Load 6 sample fair products',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                          ),
                          subtitle: const Text(
                            'Try out Momo, Tehari, Brownie & Pickle right away. You can edit or delete them anytime.',
                            style: TextStyle(fontSize: 12),
                          ),
                          value: _loadDemo,
                          onChanged: (v) => setState(() => _loadDemo = v),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.primarySoft.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.wifi_off_rounded, size: 18, color: AppTheme.primaryDark),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Works 100% offline immediately. Connect Supabase Cloud Sync anytime in Settings to sync live with your team.',
                                  style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        TextField(
                          controller: _joinCodeCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: '6-Character Team Join Code',
                            hintText: 'e.g. PK8X2M',
                            prefixIcon: Icon(Icons.key_rounded),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _urlCtrl,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'Supabase Project URL',
                            hintText: 'https://xxxx.supabase.co',
                            prefixIcon: Icon(Icons.link_rounded),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _anonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Supabase Anon Key',
                            prefixIcon: Icon(Icons.vpn_key_outlined),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppTheme.dangerSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _error!,
                            style: const TextStyle(color: AppTheme.danger, fontSize: 13),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: _busy
                            ? null
                            : (_joinMode ? _submitJoinTeam : _submitLocal),
                        icon: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(_joinMode
                                ? Icons.sync_rounded
                                : Icons.arrow_forward_rounded),
                        label: Text(
                          _joinMode
                              ? 'Connect & Join Team'
                              : "Start Papry's Kitchen",
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Currency: Bangladeshi Taka (৳ BDT) · Offline-first ledger',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class PrefsService {
  static const _kDeviceId = 'pk_device_id';
  static const _kWorkspaceId = 'pk_workspace_id';
  static const _kWorkspaceName = 'pk_workspace_name';
  static const _kJoinCode = 'pk_join_code';
  static const _kUserId = 'pk_user_id';
  static const _kUserName = 'pk_user_name';
  static const _kUserRole = 'pk_user_role';
  static const _kSupabaseUrl = 'pk_supabase_url';
  static const _kSupabaseAnonKey = 'pk_supabase_anon_key';
  static const _kLastSyncedAt = 'pk_last_synced_at';
  static const _kQuickSellMode = 'pk_quick_sell_mode';

  static const String envSupabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String envSupabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  final SharedPreferences _prefs;

  PrefsService(this._prefs);

  static Future<PrefsService> load() async {
    final prefs = await SharedPreferences.getInstance();
    return PrefsService(prefs);
  }

  Future<String> getOrCreateDeviceId() async {
    final existing = _prefs.getString(_kDeviceId);
    if (existing != null && existing.isNotEmpty) return existing;
    final id = const Uuid().v4();
    await _prefs.setString(_kDeviceId, id);
    return id;
  }

  bool get isOnboarded =>
      (workspaceId?.isNotEmpty ?? false) && (userId?.isNotEmpty ?? false);

  String? get workspaceId => _prefs.getString(_kWorkspaceId);
  String? get workspaceName => _prefs.getString(_kWorkspaceName);
  String? get joinCode => _prefs.getString(_kJoinCode);
  String? get userId => _prefs.getString(_kUserId);
  String? get userName => _prefs.getString(_kUserName);
  String get userRole => _prefs.getString(_kUserRole) ?? 'OWNER';

  Future<void> saveSession({
    required String workspaceId,
    required String workspaceName,
    required String joinCode,
    required String userId,
    required String userName,
    required String role,
  }) async {
    await _prefs.setString(_kWorkspaceId, workspaceId);
    await _prefs.setString(_kWorkspaceName, workspaceName);
    await _prefs.setString(_kJoinCode, joinCode);
    await _prefs.setString(_kUserId, userId);
    await _prefs.setString(_kUserName, userName);
    await _prefs.setString(_kUserRole, role);
  }

  Future<void> updateUserName(String name) =>
      _prefs.setString(_kUserName, name);

  String get supabaseUrl {
    final stored = _prefs.getString(_kSupabaseUrl) ?? '';
    return stored.isNotEmpty ? stored : envSupabaseUrl;
  }

  String get supabaseAnonKey {
    final stored = _prefs.getString(_kSupabaseAnonKey) ?? '';
    return stored.isNotEmpty ? stored : envSupabaseAnonKey;
  }

  bool get hasSupabaseConfig =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  Future<void> saveSupabaseConfig({
    required String url,
    required String anonKey,
  }) async {
    await _prefs.setString(_kSupabaseUrl, url.trim());
    await _prefs.setString(_kSupabaseAnonKey, anonKey.trim());
  }

  Future<void> clearSupabaseConfig() async {
    await _prefs.remove(_kSupabaseUrl);
    await _prefs.remove(_kSupabaseAnonKey);
  }

  DateTime? get lastSyncedAt {
    final raw = _prefs.getString(_kLastSyncedAt);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  Future<void> setLastSyncedAt(DateTime dt) =>
      _prefs.setString(_kLastSyncedAt, dt.toUtc().toIso8601String());

  bool get isQuickSellMode => _prefs.getBool(_kQuickSellMode) ?? true;
  Future<void> setQuickSellMode(bool value) =>
      _prefs.setBool(_kQuickSellMode, value);
}

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'data/database/app_database.dart';
import 'data/repositories/kitchen_repository.dart';
import 'data/services/image_storage_service.dart';
import 'data/services/prefs_service.dart';
import 'data/sync/supabase_sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await PrefsService.load();
  final db = AppDatabase();
  final imageStorage = ImageStorageService();
  final repository = KitchenRepository(
    db: db,
    prefs: prefs,
    imageStorage: imageStorage,
  );
  final syncService = SupabaseSyncService(
    db: db,
    repository: repository,
    prefs: prefs,
    imageStorage: imageStorage,
  );

  // Start offline-first connectivity & Realtime sync listener asynchronously.
  syncService.start();

  runApp(
    MultiProvider(
      providers: [
        Provider<PrefsService>.value(value: prefs),
        Provider<AppDatabase>.value(value: db),
        Provider<ImageStorageService>.value(value: imageStorage),
        Provider<KitchenRepository>.value(value: repository),
        ChangeNotifierProvider<SupabaseSyncService>.value(value: syncService),
      ],
      child: const PaprysKitchenApp(),
    ),
  );
}

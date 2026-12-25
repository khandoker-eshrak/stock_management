import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/constants.dart';
import 'core/theme.dart';
import 'data/services/prefs_service.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/onboarding_screen.dart';

class PaprysKitchenApp extends StatefulWidget {
  const PaprysKitchenApp({super.key});

  @override
  State<PaprysKitchenApp> createState() => _PaprysKitchenAppState();
}

class _PaprysKitchenAppState extends State<PaprysKitchenApp> {
  late bool _onboarded;

  @override
  void initState() {
    super.initState();
    _onboarded = context.read<PrefsService>().isOnboarded;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: _onboarded
          ? const HomeShell()
          : OnboardingScreen(
              onFinished: () => setState(() => _onboarded = true),
            ),
    );
  }
}

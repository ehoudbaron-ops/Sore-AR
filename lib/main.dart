import 'package:material_ui/material_ui.dart';

import 'core/l10n/app_localizations.dart';
import 'core/theme/app_theme.dart';
import 'services/ar_engine_service.dart';
import 'services/history_storage_service.dart';
import 'services/level_sensor_service.dart';
import 'services/preferences_service.dart';
import 'viewmodels/history_view_model.dart';
import 'viewmodels/level_view_model.dart';
import 'viewmodels/measure_view_model.dart';
import 'views/home_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SoreArApp());
}

/// Application racine Sore/AR.
class SoreArApp extends StatefulWidget {
  const SoreArApp({
    super.key,
    this.arEngineService,
    this.preferencesService,
    this.levelSensorService,
    this.historyStorageService,
    this.locale,
  });

  final ArEngineService? arEngineService;
  final PreferencesService? preferencesService;
  final LevelSensorService? levelSensorService;
  final HistoryStorageService? historyStorageService;
  final Locale? locale;

  @override
  State<SoreArApp> createState() => _SoreArAppState();
}

class _SoreArAppState extends State<SoreArApp> {
  late final MeasureViewModel _measureViewModel;
  late final LevelViewModel _levelViewModel;
  late final HistoryViewModel _historyViewModel;

  @override
  void initState() {
    super.initState();
    _measureViewModel = MeasureViewModel(
      arEngine: widget.arEngineService ?? PlatformArEngineService(),
      preferences: widget.preferencesService ?? PlatformPreferencesService(),
    )..initialize();

    _levelViewModel = LevelViewModel(
      sensorService: widget.levelSensorService ?? PlatformLevelSensorService(),
    )..start();

    _historyViewModel = HistoryViewModel(
      storage: widget.historyStorageService ?? LocalHistoryStorageService(),
    )..initialize();
  }

  @override
  void dispose() {
    _measureViewModel.dispose();
    _levelViewModel.dispose();
    _historyViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Sore/AR',
      locale: widget.locale,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: HomeShell(
        measureViewModel: _measureViewModel,
        levelViewModel: _levelViewModel,
        historyViewModel: _historyViewModel,
      ),
    );
  }
}

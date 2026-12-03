import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_localizations.dart';
import '../viewmodels/history_view_model.dart';
import '../viewmodels/level_view_model.dart';
import '../viewmodels/measure_view_model.dart';
import 'history_screen.dart';
import 'level_screen.dart';
import 'measure_screen.dart';

/// Coquille de navigation principale à 3 onglets : Mesurer, Niveau, Historique.
/// Met en pause ARCore hors de l'onglet Mesurer et n'active le capteur Niveau
/// que sur l'onglet Niveau pour éviter toute surchauffe ou conflit matériel.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.measureViewModel,
    required this.levelViewModel,
    required this.historyViewModel,
  });

  final MeasureViewModel measureViewModel;
  final LevelViewModel levelViewModel;
  final HistoryViewModel historyViewModel;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    widget.measureViewModel.setArActive(true);
    widget.levelViewModel.setActive(false);
  }

  void _onTabSelected(int index) {
    if (_selectedIndex == index) return;
    setState(() => _selectedIndex = index);
    widget.measureViewModel.setArActive(index == 0);
    widget.levelViewModel.setActive(index == 1);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    final pages = <Widget>[
      MeasureScreen(
        viewModel: widget.measureViewModel,
        historyViewModel: widget.historyViewModel,
      ),
      LevelScreen(viewModel: widget.levelViewModel),
      HistoryScreen(
        historyViewModel: widget.historyViewModel,
        measureViewModel: widget.measureViewModel,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _onTabSelected,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.square_foot_outlined),
            selectedIcon: const Icon(Icons.square_foot_rounded),
            label: l10n.tabMeasure,
          ),
          NavigationDestination(
            icon: const Icon(Icons.compass_calibration_outlined),
            selectedIcon: const Icon(Icons.compass_calibration_rounded),
            label: l10n.tabLevel,
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: const Icon(Icons.history_rounded),
            label: l10n.tabHistory,
          ),
        ],
      ),
    );
  }
}

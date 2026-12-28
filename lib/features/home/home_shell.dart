import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/widgets.dart';
import '../history/history_screen.dart';
import '../list/list_logic.dart';
import '../list/list_screen.dart';
import '../pantry/pantry.dart';
import 'house_screen.dart';
import 'tab_messenger.dart';

/// From this width on, the tabs are a column on the left.
const wideLayout = 840.0;

/// The four tabs. Each keeps its scroll position and typed text.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  static const _tabs = <Widget>[
    ListScreen(),
    PantryScreen(),
    HistoryScreen(),
    HouseScreen(),
  ];

  static const _destinations = [
    ('Lista', Icons.checklist_rounded, Icons.checklist_rounded),
    ('Despensa', Icons.kitchen_outlined, Icons.kitchen_rounded),
    ('Histórico', Icons.insights_rounded, Icons.insights_rounded),
    ('Casa', Icons.home_outlined, Icons.home_rounded),
  ];

  int _index = 0;

  /// Tabs are built on the first visit and kept from then on.
  final _visited = {0};

  final _messengers = [
    for (final _ in _tabs) GlobalKey<ScaffoldMessengerState>(),
  ];

  @override
  void initState() {
    super.initState();
    ref.read(tabMessengerProvider).attach(_messengers[_index]);
  }

  void _open(int i) {
    if (i != _index) {
      _messengers[_index].currentState?.removeCurrentSnackBar();
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(tabMessengerProvider).attach(_messengers[i]);
    setState(() {
      _index = i;
      _visited.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    final totals = ref.watch(cartTotalsProvider);
    // On a computer or a tablet on its side the tabs go to the left.
    final wide = MediaQuery.sizeOf(context).width >= wideLayout;
    final content = Column(
      children: [
        const SyncBanner(),
        Expanded(
          child: IndexedStack(
            index: _index,
            children: [
              for (final (i, tab) in _tabs.indexed)
                // Its own messenger, so messages show above the tab's
                // bottom bar instead of over it.
                if (_visited.contains(i))
                  ScaffoldMessenger(key: _messengers[i], child: tab)
                else
                  const SizedBox.shrink(),
            ],
          ),
        ),
        if (_index != 0 && totals.checked > 0)
          Material(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: ListTile(
              dense: true,
              textColor: Theme.of(context).colorScheme.onPrimaryContainer,
              iconColor: Theme.of(context).colorScheme.onPrimaryContainer,
              leading: const Icon(Icons.shopping_cart_rounded),
              title: Text(
                'Compra em andamento · ${totals.checked} de ${totals.count}',
              ),
              trailing: const Text('Continuar'),
              onTap: () => openShopping(context),
            ),
          ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Row(
          children: [
            if (wide)
              NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: _open,
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (final (label, icon, selected) in _destinations)
                    NavigationRailDestination(
                      icon: Icon(icon),
                      selectedIcon: Icon(selected),
                      label: Text(label),
                    ),
                ],
              ),
            // The key keeps the tabs' state when the window changes size.
            Expanded(key: const ValueKey('tabs'), child: content),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _open,
              destinations: [
                for (final (label, icon, selected) in _destinations)
                  NavigationDestination(
                    icon: Icon(icon),
                    selectedIcon: Icon(selected),
                    label: label,
                  ),
              ],
            ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

class HomeTabNavigationNotifier extends StateNotifier<int> {
  HomeTabNavigationNotifier() : super(0);

  void setTab(int index) {
    state = index;
  }

  /// Forces the navigation state back to Home View (Tab 0)
  void reset() {
    state = 0;
  }
}

final homeTabNavigationProvider =
StateNotifierProvider<HomeTabNavigationNotifier, int>((ref) {
  return HomeTabNavigationNotifier();
});
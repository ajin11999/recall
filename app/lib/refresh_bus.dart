import 'package:flutter/foundation.dart';

/// Shared mutation notification bus so IndexedStack tabs refresh cleanly
/// whenever items, locations, labels, maintenance, or manuals change.
class RecallRefreshBus extends ChangeNotifier {
  int _version = 0;

  int get version => _version;

  void notifyDataChanged() {
    _version++;
    notifyListeners();
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

const discoverBranchIndex = 0;
const libraryBranchIndex = 1;

final currentVisibleBranchIndexProvider = StateProvider<int>(
  (ref) => discoverBranchIndex,
);

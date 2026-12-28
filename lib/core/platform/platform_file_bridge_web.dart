bool isSocketException(Object? error) => false;

String? httpExceptionReason(Object error) => null;

dynamic fileForPath(String path) => null;

bool fileExistsSync(String path) => false;

Future<bool> fileExists(String path) async => false;

Future<int> fileLength(String path) async => 0;

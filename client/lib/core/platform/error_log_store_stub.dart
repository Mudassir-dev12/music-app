import 'error_log_store_interface.dart';

class DefaultErrorLogStore implements ErrorLogStore {
  List<String> _memory = [];

  @override
  Future<List<String>> readLines() async => List.unmodifiable(_memory);

  @override
  Future<void> writeLines(List<String> lines) async {
    _memory = List.of(lines);
  }

  @override
  Future<void> clear() async {
    _memory = [];
  }
}

ErrorLogStore createErrorLogStore() => DefaultErrorLogStore();

abstract class ErrorLogStore {
  Future<List<String>> readLines();
  Future<void> writeLines(List<String> lines);
  Future<void> clear();
}

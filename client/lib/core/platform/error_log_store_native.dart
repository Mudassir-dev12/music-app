import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'error_log_store_interface.dart';

class NativeErrorLogStore implements ErrorLogStore {
  final String? _customPath;
  File? _file;

  NativeErrorLogStore({String? customPath}) : _customPath = customPath;

  Future<File> _getFile() async {
    if (_file != null) return _file!;
    if (_customPath != null) {
      _file = File(_customPath!);
      return _file!;
    }
    final dir = await getApplicationSupportDirectory();
    final logDir = Directory('${dir.path}/logs');
    if (!await logDir.exists()) {
      await logDir.create(recursive: true);
    }
    _file = File('${logDir.path}/error_log.jsonl');
    return _file!;
  }

  @override
  Future<List<String>> readLines() async {
    try {
      final f = await _getFile();
      if (!await f.exists()) return const [];
      return await f.readAsLines();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> writeLines(List<String> lines) async {
    try {
      final f = await _getFile();
      await f.writeAsString(lines.isEmpty ? '' : '${lines.join('\n')}\n', flush: true);
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    try {
      final f = await _getFile();
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }
}

ErrorLogStore createErrorLogStore() => NativeErrorLogStore();

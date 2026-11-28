import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../platform/error_log_store.dart';

/// Scrubs URLs with query strings, JWT/Bearer tokens, emails, and trims length.
String scrubSensitiveText(String input, {int maxLength = 400}) {
  var out = input;

  // 1. Strip query strings from any URL (e.g. ?t=... or ?token=...)
  out = out.replaceAllMapped(
    RegExp(r'(https?://[^\s?]+)\?[^\s]*'),
    (m) => '${m.group(1)}?[REDACTED]',
  );

  // 2. Redact Bearer tokens and JWT-like strings
  out = out.replaceAll(
    RegExp(r'Bearer\s+[A-Za-z0-9\-_\.=]+', caseSensitive: false),
    'Bearer [REDACTED]',
  );
  out = out.replaceAll(
    RegExp(r'\beyJ[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\b'),
    '[JWT_REDACTED]',
  );

  // 3. Redact email addresses
  out = out.replaceAll(
    RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}'),
    '[EMAIL_REDACTED]',
  );

  // 4. Redact password/token/key assignments
  out = out.replaceAllMapped(
    RegExp(r'\b(password|passwd|secret|token|api_key|t)\s*[:=]\s*[^\s,;]+',
        caseSensitive: false),
    (m) => '${m.group(1)}=[REDACTED]',
  );

  if (out.length > maxLength) {
    out = '${out.substring(0, maxLength)}...';
  }
  return out;
}

class ErrorLogEntry {
  const ErrorLogEntry({
    required this.timestamp,
    required this.errorType,
    required this.message,
    required this.stack,
    required this.appVersion,
    required this.platform,
  });

  final DateTime timestamp;
  final String errorType;
  final String message;
  final String stack;
  final String appVersion;
  final String platform;

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'error_type': errorType,
        'message': message,
        'stack': stack,
        'app_version': appVersion,
        'platform': platform,
      };

  factory ErrorLogEntry.fromJson(Map<String, dynamic> json) => ErrorLogEntry(
        timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
            DateTime.now(),
        errorType: (json['error_type'] as String?) ?? 'Error',
        message: (json['message'] as String?) ?? '',
        stack: (json['stack'] as String?) ?? '',
        appVersion: (json['app_version'] as String?) ?? '1.0.0+1',
        platform: (json['platform'] as String?) ?? 'unknown',
      );
}

class ErrorLogService {
  static const int maxEntries = 200;
  static const String appVersion = '1.0.0+1';

  ErrorLogService({ErrorLogStore? store})
      : _store = store ?? createErrorLogStore();

  final ErrorLogStore _store;
  final List<ErrorLogEntry> _entries = [];
  bool _loaded = false;

  String get _platformLabel =>
      kIsWeb ? 'web' : defaultTargetPlatform.name;

  Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    final lines = await _store.readLines();
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      try {
        final decoded = jsonDecode(line) as Map<String, dynamic>;
        _entries.add(ErrorLogEntry.fromJson(decoded));
      } catch (_) {}
    }
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
  }

  List<ErrorLogEntry> get entries => List.unmodifiable(_entries);

  Future<void> record(
    Object error,
    StackTrace? stack, {
    String? errorType,
  }) async {
    if (!_loaded) await init();

    final entry = ErrorLogEntry(
      timestamp: DateTime.now().toUtc(),
      errorType: scrubSensitiveText(
        errorType ?? error.runtimeType.toString(),
        maxLength: 80,
      ),
      message: scrubSensitiveText(error.toString(), maxLength: 400),
      stack: scrubSensitiveText(stack?.toString() ?? '', maxLength: 1000),
      appVersion: appVersion,
      platform: _platformLabel,
    );

    if (_entries.length >= maxEntries) {
      _entries.removeAt(0);
    }
    _entries.add(entry);

    await _store.writeLines(
      _entries.map((e) => jsonEncode(e.toJson())).toList(),
    );
  }

  Future<void> clear() async {
    _entries.clear();
    await _store.clear();
  }

  String formatReport() {
    final buf = StringBuffer()
      ..writeln('Melodia Diagnostic Report')
      ..writeln('Version: $appVersion')
      ..writeln('Platform: $_platformLabel')
      ..writeln('Entries: ${_entries.length}')
      ..writeln('---');

    for (final e in _entries.reversed.take(20)) {
      buf.writeln('[${e.timestamp.toIso8601String()}] ${e.errorType}: ${e.message}');
      if (e.stack.isNotEmpty) {
        buf.writeln(e.stack.split('\n').take(4).join('\n'));
      }
      buf.writeln('---');
    }
    return buf.toString();
  }
}

final errorLogService = ErrorLogService();

final errorLogProvider = Provider<ErrorLogService>((ref) => errorLogService);

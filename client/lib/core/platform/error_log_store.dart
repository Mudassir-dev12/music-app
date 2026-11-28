export 'error_log_store_interface.dart';
export 'error_log_store_stub.dart'
    if (dart.library.io) 'error_log_store_native.dart'
    if (dart.library.js_interop) 'error_log_store_web.dart';

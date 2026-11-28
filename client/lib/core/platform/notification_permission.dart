export 'notification_permission_interface.dart';
export 'notification_permission_stub.dart'
    if (dart.library.io) 'notification_permission_native.dart'
    if (dart.library.js_interop) 'notification_permission_web.dart';

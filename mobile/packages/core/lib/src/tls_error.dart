// Whether an error from the HTTP client is a TLS handshake or certificate failure. dart:io does not exist on the web
// build, which has no such errors to look at.
export 'tls_error_stub.dart' if (dart.library.io) 'tls_error_io.dart';

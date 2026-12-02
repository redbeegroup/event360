import 'dart:io' show HandshakeException, TlsException;

/// A failed TLS handshake or certificate check: the request never reached the server.
bool isTlsFailure(Object? error) => error is HandshakeException || error is TlsException;

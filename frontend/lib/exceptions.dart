class MitlistException implements Exception {
  final String message;
  const MitlistException(this.message);

  @override
  String toString() => 'MitlistException: $message';
}

class NotFoundException extends MitlistException {
  const NotFoundException(super.message);
}

class UnauthorizedException extends MitlistException {
  const UnauthorizedException(super.message);
}

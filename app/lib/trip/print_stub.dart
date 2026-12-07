/// Printing is a browser feature; elsewhere it does nothing.
void printPage() {}

/// The Web Share API is a browser feature; elsewhere sharing is unavailable.
Future<void> shareText(String text) =>
    Future.error(UnsupportedError('share unavailable'));

/// Where the package writes its own notes; nowhere unless the app asks.
void Function(String message)? proctorLogger;

void proctorLog(String Function() message) {
  final logger = proctorLogger;
  if (logger != null) logger(message());
}

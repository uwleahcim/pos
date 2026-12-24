import '../api.dart';

/// What a place says in its middle when it could not be filled (`MiddleWords`, docs/one-look.md). [what]
/// names what would be there: "The menu". Either no hub answered, which the top bar says too, or one did
/// and would not give it: then the hub's own words go along, since they are all anybody has to go on.
String notRead(ApiException err, String what) {
  if (err.status == null) return '$what could not be read.';
  return '$what could not be read. The hub said: ${(err.detail?['message'] as String?) ?? err.message}';
}

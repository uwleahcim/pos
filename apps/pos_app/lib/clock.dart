import 'dart:ui' show PlatformDispatcher;

/// The one way the app writes a time of day, a day and a length of time (docs/one-look.md, "One clock, one way to
/// write a day").
///
/// A time is written as the device writes its own: "6:05 PM", and "18:05" where its 24-hour time is on. A day is
/// "Nov 21", "Sat, Nov 21" where its weekday helps, and has its year when that is another one. A length of time is
/// "45 min" or "1 h 5 min". These are the words people read: what the hub is told and what it answers stays as it is
/// ("18:05", "2026-11-21").

/// Whether the device writes its hours to 24 (24-Hour Time in the settings of an iPad or a Mac). A test puts its own
/// device here.
bool Function() hoursTo24 = () => PlatformDispatcher.instance.alwaysUse24HourFormat;

String _two(int n) => n.toString().padLeft(2, '0');
int _twelve(int hour) => hour % 12 == 0 ? 12 : hour % 12;

/// "6:05 PM", "12:00 AM". What the hub prints and texts has AM and PM whatever this device is set to: where its
/// paper is shown, [to24] is false.
String hourWords(int hour, int minute, {int? second, bool? to24}) {
  final rest = '${_two(minute)}${second == null ? '' : ':${_two(second)}'}';
  if (to24 ?? hoursTo24()) return '${_two(hour)}:$rest';
  return '${_twelve(hour)}:$rest ${hour < 12 ? 'AM' : 'PM'}';
}

/// So many minutes after midnight, in the fewest letters: "2 PM", "2:30 PM"; "14:00" to 24 hours.
String hourShort(int minutes, {bool? to24}) {
  final hour = minutes ~/ 60, minute = minutes % 60;
  if (minute > 0 || (to24 ?? hoursTo24())) return hourWords(hour, minute, to24: to24);
  return '${_twelve(hour)} ${hour < 12 ? 'AM' : 'PM'}';
}

/// The time of day of [at]; with its [seconds] where one thing is held beside another.
String timeWords(DateTime at, {bool seconds = false}) =>
    hourWords(at.hour, at.minute, second: seconds ? at.second : null);

/// The time of day of a moment the hub gives in milliseconds, on the terminal's clock.
String clockTime(int ms) => timeWords(DateTime.fromMillisecondsSinceEpoch(ms));

/// A time the hub gives as "18:05" (a booking's), as this device writes it; what is no time stays as it came.
/// [brief], on a table of the map where every letter counts, leaves AM and PM away: a table booked for "6:30".
String hubTimeWords(String time, {bool brief = false}) {
  final parts = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(time);
  if (parts == null) return time;
  final hour = int.parse(parts[1]!), minute = int.parse(parts[2]!);
  if (hour > 23 || minute > 59) return time;
  final words = hourWords(hour, minute);
  return brief ? words.split(' ').first : words;
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Sat".
String weekdayShort(DateTime day) => _weekdays[day.weekday - 1];

/// "Nov 21"; beside [now], "Nov 21, 2025" for a day of another year.
String monthDay(DateTime day, {DateTime? now}) =>
    '${_months[day.month - 1]} ${day.day}${now == null || day.year == now.year ? '' : ', ${day.year}'}';

/// "Sat, Nov 21"; beside [now], "Fri, Nov 21, 2025" for a day of another year.
String weekdayDay(DateTime day, {DateTime? now}) => '${weekdayShort(day)}, ${monthDay(day, now: now)}';

/// "Nov 2025".
String monthYear(DateTime at) => '${_months[at.month - 1]} ${at.year}';

/// How many days [day] is after the day of [now]: 0 is today, 1 tomorrow, -1 yesterday. Counted by the calendar: the
/// night the clocks go forward has 23 hours, and the day before it is no less yesterday.
int daysAfter(DateTime day, DateTime now) =>
    DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

/// A day gone by, in the middle of a sentence: "today", "yesterday", "Nov 3", "Nov 3, 2025".
String dayGone(DateTime day, DateTime now) => switch (daysAfter(day, now)) {
  0 => 'today',
  -1 => 'yesterday',
  _ => monthDay(day, now: now),
};

/// The same after a name or a word that wants it: "today", "yesterday", "on Nov 3" ("Enrolled by Mike on Nov 3").
String onDayGone(DateTime day, DateTime now) {
  final words = dayGone(day, now);
  return words.contains(' ') ? 'on $words' : words;
}

/// A time on a day that has its words: "yesterday 3:05 PM", and after a date with a comma, "Sat, Nov 21, 3:05 PM".
String onDay(String day, String time) => day.contains(' ') ? '$day, $time' : '$day $time';

/// When something was, in a list of what was: "3:05 PM" today, "yesterday 3:05 PM", "Nov 3, 3:05 PM".
String whenGone(int ms, DateTime now) {
  final day = dayGone(DateTime.fromMillisecondsSinceEpoch(ms), now);
  return day == 'today' ? clockTime(ms) : onDay(day, clockTime(ms));
}

/// A length of time: "45 min", "1 h", "1 h 5 min". (A timer that is held beside a limit set in minutes, a ticket on a
/// kitchen screen or the badge of a table, counts in minutes however many they are.)
String lengthWords(int minutes) {
  if (minutes < 60) return '${minutes < 0 ? 0 : minutes} min';
  final rest = minutes % 60;
  return '${minutes ~/ 60} h${rest == 0 ? '' : ' $rest min'}';
}

/// How long ago something was, for a line that says how fresh a thing is: "just now", "4 min ago", "3 h ago", and from
/// a day on its day, "yesterday" or "Nov 3".
String agoWords(DateTime at, DateTime now) {
  final gone = now.difference(at);
  if (gone.inMinutes < 1) return 'just now';
  if (gone.inHours >= 24) return dayGone(at, now);
  return '${lengthWords(gone.inHours < 1 ? gone.inMinutes : gone.inHours * 60)} ago';
}

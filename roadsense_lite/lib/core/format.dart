// Small, dependency-free formatting helpers (no intl package needed).

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String two(int n) => n.toString().padLeft(2, '0');

/// 850 m, 3.2 km, 24 km
String formatDistance(double metres) {
  if (metres < 1000) return '${metres.round()} m';
  final km = metres / 1000;
  return km < 10 ? '${km.toStringAsFixed(1)} km' : '${km.round()} km';
}

/// Distance split into value + unit for big number displays.
(String, String) distanceParts(double metres) {
  if (metres < 1000) return ('${metres.round()}', 'm');
  final km = metres / 1000;
  return (km < 100 ? km.toStringAsFixed(km < 10 ? 2 : 1) : '${km.round()}', 'km');
}

/// 45 s, 12 min, 1 h 05 min
String formatDuration(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds} s';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  return '${d.inHours} h ${two(d.inMinutes % 60)} min';
}

/// 05:07 or 1:05:07
String formatClock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

String formatTime(DateTime t) => '${two(t.hour)}:${two(t.minute)}';

/// Mon, 22 Dec
String formatDate(DateTime t) => '${_days[t.weekday - 1]}, ${t.day} ${_months[t.month - 1]}';

/// Today, 21:40 / Yesterday, 08:10 / Mon, 22 Dec · 21:40
String formatDayTime(DateTime t, {DateTime? now}) {
  final today = _dateOnly(now ?? DateTime.now());
  final day = _dateOnly(t);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today, ${formatTime(t)}';
  if (diff == 1) return 'Yesterday, ${formatTime(t)}';
  return '${formatDate(t)} · ${formatTime(t)}';
}

/// just now / 5 min ago / 3 h ago / 2 days ago / 22 Dec 2025
String timeAgo(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 7) return d.inDays == 1 ? 'yesterday' : '${d.inDays} days ago';
  return '${t.day} ${_months[t.month - 1]} ${t.year}';
}

String greeting(DateTime t) {
  if (t.hour < 12) return 'Good morning';
  if (t.hour < 17) return 'Good afternoon';
  return 'Good evening';
}

DateTime _dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);

String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : (many ?? '${one}s')}';

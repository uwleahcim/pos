part of '../location_settings_screen.dart';

/// The time clock's card: whether the location uses it and how it counts the hours (the switches wait for
/// the screen's Save), and the way to the hours themselves.
mixin _LocationClock on _LocationSettingsCore {
  /// The way to the hours: under the time clock's switches for a manager, by itself for someone who was
  /// handed the hours and not the settings.
  Widget _hoursRow(BuildContext context) => ListTile(
    key: const ValueKey('time-clock-hours'),
    leading: const Icon(Icons.schedule),
    title: const Text('Hours'),
    subtitle: const Text('Who is on the clock, what each person worked, and corrections'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TimeClockScreen(api: widget.api, token: widget.token, device: widget.device),
      ),
    ),
  );

  /// The time clock: whether the location uses it (off until a manager turns it on), whether a break counts
  /// as time worked, the day the pay week starts on, and the way to the hours. Each waits for Save. A
  /// hub older than the clock has none of it.
  Widget _clockCard(BuildContext context) {
    final clock = _clockDraft ?? _clock;
    void set(ClockSetting next) => setState(() => _clockDraft = next);
    if (clock == null) {
      return const Card(
        child: ListTile(
          key: ValueKey('time-clock-none'),
          leading: Icon(Icons.punch_clock_outlined),
          title: Text('Time clock'),
          subtitle: Text('The hub has not answered about the time clock (an older hub: update it)'),
        ),
      );
    }
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            key: const ValueKey('time-clock-enabled'),
            secondary: const Icon(Icons.punch_clock_outlined),
            value: clock.enabled,
            onChanged: _saving ? null : (on) => set(clock.copyWith(enabled: on)),
            title: const Text('Time clock'),
            subtitle: Text(
              clock.enabled
                  ? 'Staff clock in and out and take breaks with their own PIN: Time clock on the sign-in '
                        'screen, or in the menu once signed in'
                  : 'Off: nobody is asked to clock in',
            ),
          ),
          if (clock.enabled) ...[
            SwitchListTile(
              key: const ValueKey('time-clock-breaks-paid'),
              value: clock.breaksPaid,
              onChanged: _saving ? null : (on) => set(clock.copyWith(breaksPaid: on)),
              title: const Text('Breaks count as time worked'),
              subtitle: Text(
                clock.breaksPaid ? 'A break stays in the hours' : 'Off: a break is taken out of the hours',
              ),
            ),
            // the words and the two days side by side where they fit, the days under the words where they
            // do not (a narrow phone, large type)
            Padding(
              key: const ValueKey('time-clock-week-row'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Text('The pay week starts on', style: Theme.of(context).textTheme.bodyLarge),
                    SegmentedButton<String>(
                      key: const ValueKey('time-clock-week'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'mon', label: Text('Monday')),
                        ButtonSegment(value: 'sun', label: Text('Sunday')),
                      ],
                      selected: {clock.weekStarts},
                      onSelectionChanged: _saving ? null : (picked) => set(clock.copyWith(weekStarts: picked.first)),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const Divider(height: 1),
          _hoursRow(context),
        ],
      ),
    );
  }
}

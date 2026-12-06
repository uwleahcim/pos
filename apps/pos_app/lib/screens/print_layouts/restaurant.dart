part of '../print_layouts_screen.dart';

/// The restaurant's own details, where a field prints one of them (docs/restaurant-details.md): the note
/// under such a field, and the way to the page they are typed on.
mixin _PrintLayoutsRestaurant on _PrintLayoutsCore, _PrintLayoutsPreview {
  /// The restaurant's details, from a field that prints one of them: typed and saved on their own page,
  /// over the editor, which keeps what is being laid out. The sample then says what was saved.
  Future<void> _openRestaurantDetails() async {
    final saved = await Navigator.of(context).push<RestaurantDetails>(
      PosPageRoute(
        builder: (_) => RestaurantDetailsScreen(api: widget.api, token: widget.token),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() {
      _restaurant = saved;
      if (_selectedTicket == null) _hubPreviewPages = null;
    });
    _scheduleHubPreview(immediate: true);
  }

  /// Under a field that prints one of the restaurant's details: a word when the sample's restaurant is made
  /// up or the detail is empty (it prints nothing then), and the way to where the details are typed.
  List<Widget> _restaurantNote(BuildContext context, LayoutElement el) {
    final place = _restaurant;
    if (place == null) return const []; // a hub older than the details: its fields say what they print
    final theme = Theme.of(context);
    final typed = switch (el.field) {
      'restaurant_name' => place.name,
      'restaurant_address' => place.address.join(),
      'restaurant_phone' => place.phone,
      'restaurant_fax' => place.fax,
      'restaurant_email' => place.email,
      'restaurant_website' => place.website,
      _ => place.hours.join(),
    };
    final word = place.madeUp
        ? 'The sample shows a made-up restaurant: yours has no details yet.'
        : typed.isEmpty
        ? 'Nothing is typed for it yet, so it prints nothing.'
        : null;
    return [
      if (word != null) ...[
        Text(
          word,
          key: ValueKey('restaurant-note:${el.id}'),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
      ],
      ActionChip(
        key: ValueKey('restaurant-open:${el.id}'),
        avatar: const Icon(Icons.storefront_outlined, size: 18),
        label: const Text('Restaurant details…'),
        onPressed: _openRestaurantDetails,
      ),
      const SizedBox(height: 10),
    ];
  }
}

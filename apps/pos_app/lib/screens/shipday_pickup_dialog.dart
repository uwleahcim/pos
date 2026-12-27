import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../shipday.dart';
import 'compact.dart';

/// What Shipday is told of the restaurant with a delivery the POS sends it (docs/shipday.md, "Sending a POS
/// delivery to Shipday"): its name, and the address a driver picks up at. Left empty, the hub's own name
/// for the restaurant and the address the delivery fee starts from stand in, and the dialog says which
/// those are. Saved on the hub; a delivery sent from then on carries them.
class ShipdayPickupDialog extends StatefulWidget {
  const ShipdayPickupDialog({super.key, required this.api, required this.token, required this.setting});

  final PosApi api;
  final String token;
  final ShipdaySetting setting;

  /// As long as Shipday's page for a delivery takes them.
  static const nameMax = 80;
  static const addressMax = 200;

  @override
  State<ShipdayPickupDialog> createState() => _ShipdayPickupDialogState();
}

class _ShipdayPickupDialogState extends State<ShipdayPickupDialog> {
  late final _name = TextEditingController(text: widget.setting.pickupName ?? '');
  late final _address = TextEditingController(text: widget.setting.pickupAddress ?? '');
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.saveShipdaySetting(
        widget.token,
        pickupName: _name.text.trim(),
        pickupAddress: _address.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = err.detail?['message'] as String? ?? err.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final known = widget.setting.pickupDefault ?? const ShipdayPickup();
    String empty(String has, String from, String none) => has.isEmpty ? none : 'Left empty: $has ($from)';
    return AlertDialog(
      title: const Text('Shipday pickup'),
      insetPadding: boxInset(context),
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context, const EdgeInsets.fromLTRB(20, 12, 20, 0)),
      content: SizedBox(
        width: adaptiveDialogWidth(context, compactWidth: 380, mediumWidth: 500, expandedWidth: 580),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A delivery sent to Shipday from the POS says where its driver picks it up. Shipday needs both.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('shipday-pickup-name'),
                controller: _name,
                maxLength: ShipdayPickupDialog.nameMax,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: "Restaurant's name",
                  hintText: known.name.isEmpty ? null : known.name,
                  helperText: empty(known.name, "the hub's name", 'The hub has no name of its own for the restaurant'),
                  helperMaxLines: 3,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('shipday-pickup-address'),
                controller: _address,
                maxLength: ShipdayPickupDialog.addressMax,
                keyboardType: TextInputType.streetAddress,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Pickup address',
                  hintText: known.address.isEmpty ? null : known.address,
                  helperText: empty(
                    known.address,
                    "the delivery fee's address",
                    'No address is set for the delivery fee either',
                  ),
                  helperMaxLines: 3,
                  counterText: '',
                ),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_message!, style: TextStyle(color: scheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('shipday-pickup-save'),
          onPressed: _busy ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

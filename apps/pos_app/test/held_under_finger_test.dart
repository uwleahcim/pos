// What was tapped stays under the finger (docs/motion.md):
//
// - a row tapped under one that is open stands still while that one folds: the list is scrolled back by
//   what is lost above the tap, in the same frames;
// - at the top of a list there is nothing to scroll back, and the row goes up as it did;
// - what folds under the tap, and what folds with no tap, moves no list;
// - nor does a row that is put elsewhere in its list as it folds, nor one that is only kept out of sight;
// - settings in settings that fold together go as one: one edge moves, not two.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/fold_away.dart';
import 'package:pos_app/screens/theme.dart';

final _theme = PosTheme.light();

const _head = 56.0;
const _more = 300.0;

/// Forty rows, one open at a time: a tap on a row's head opens it and folds the one that was open.
class _Rows extends StatefulWidget {
  const _Rows({this.open = 2, this.reduce = false, this.inner = false, this.lazy = false, this.kept = false});

  final int? open;
  final bool reduce;

  /// Every row's settings hold settings of their own, out while the row is.
  final bool inner;
  final bool lazy;

  /// A row that is scrolled away is kept as it is (as one is whose field is being typed in).
  final bool kept;

  @override
  State<_Rows> createState() => _RowsState();
}

class _RowsState extends State<_Rows> {
  late int? open = widget.open;
  var innerOut = true; // the settings in the open row's settings are out too
  var order = [for (var n = 0; n < 40; n++) n];
  final scroll = ScrollController();

  /// What is open is changed from elsewhere: nobody tapped a row for it.
  void set({required int? open, bool? innerOut}) => setState(() {
    this.open = open;
    this.innerOut = innerOut ?? this.innerOut;
  });

  /// Row [n] is folded and stands before row [other] from now on.
  void _foldBefore(int n, int other) => setState(() {
    open = null;
    order = [...order]..remove(n);
    order.insert(order.indexOf(other), n);
  });

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Widget _row(int n) => widget.kept ? _Kept(key: ValueKey('row:$n'), child: _plain(n)) : _plain(n);

  Widget _plain(int n) => Column(
    key: widget.kept ? null : ValueKey('row:$n'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InkWell(
        key: ValueKey('head:$n'),
        onTap: () => setState(() => open = open == n ? null : n),
        child: SizedBox(
          height: _head,
          child: Row(
            children: [
              Expanded(child: Text('Row $n')),
              TextButton(
                key: ValueKey('before:$n'),
                onPressed: open == null ? null : () => _foldBefore(open!, n),
                child: const Text('Before'),
              ),
            ],
          ),
        ),
      ),
      Unfold(
        key: ValueKey('fold:$n'),
        open: open == n,
        builder: (context) => Column(
          children: [
            SizedBox(
              key: ValueKey('more:$n'),
              height: _more,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('More of $n'),
                  TextButton(key: ValueKey('first:$n'), onPressed: () => _foldBefore(n, 0), child: const Text('First')),
                ],
              ),
            ),
            if (widget.inner)
              Unfold(
                open: open == n && innerOut,
                builder: (context) => SizedBox(key: ValueKey('inner:$n'), height: 100, child: Text('Inner of $n')),
              ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: _theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: widget.reduce),
      child: child!,
    ),
    home: Scaffold(
      appBar: AppBar(title: const Text('Rows')),
      body: widget.lazy
          ? ListView.builder(controller: scroll, itemCount: 40, itemBuilder: (context, n) => _row(order[n]))
          : ListView(controller: scroll, children: [for (final n in order) _row(n)]),
    ),
  );
}

class _Kept extends StatefulWidget {
  const _Kept({super.key, required this.child});

  final Widget child;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));

/// A place on the screen, to less than a hair: the list goes back by sums of fractions.
Matcher _at(double y) => closeTo(y, 0.001);
double _top(WidgetTester tester, String key) => tester.getTopLeft(_key(key)).dy;
_RowsState _state(WidgetTester tester) => tester.state<_RowsState>(find.byType(_Rows));

/// The rows on the screen, scrolled to [at].
Future<_RowsState> _show(WidgetTester tester, _Rows rows, {double at = 0}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(rows);
  final state = _state(tester);
  state.scroll.jumpTo(at);
  await tester.pump();
  return state;
}

/// Every frame of a fold: where [key] stands in each.
Future<List<double>> _frames(WidgetTester tester, String key) async {
  final tops = <double>[];
  for (var frame = 0; frame < 30; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    tops.add(_top(tester, key));
  }
  await tester.pumpAndSettle(); // (the ink of the tap takes longer than the fold)
  tops.add(_top(tester, key));
  return tops;
}

void main() {
  testWidgets('a row tapped under an open one stands still while that one folds', (tester) async {
    final state = await _show(tester, const _Rows(), at: 340);
    final was = _top(tester, 'head:3');
    final above = _top(tester, 'head:2');

    await tester.tap(_key('head:3'));
    final tops = await _frames(tester, 'head:3');

    expect(tops, everyElement(_at(was)), reason: 'in no frame is the tapped row anywhere else');
    expect(_key('more:2'), findsNothing, reason: 'what was open above is gone');
    expect(_key('more:3'), findsOneWidget);
    expect(_top(tester, 'head:2'), _at(above + _more), reason: 'the rows above came down instead');
    expect(state.scroll.offset, _at(40));
  });

  testWidgets('it is so in a list that builds its rows as they come, too', (tester) async {
    final state = await _show(tester, const _Rows(lazy: true), at: 340);
    final was = _top(tester, 'head:4');

    await tester.tap(_key('head:4'));
    final tops = await _frames(tester, 'head:4');

    expect(tops, everyElement(_at(was)));
    expect(state.scroll.offset, _at(40));
  });

  testWidgets('at the top of a list there is nothing to scroll back: the row goes up', (tester) async {
    final state = await _show(tester, const _Rows(open: 0));
    final was = _top(tester, 'head:1');

    await tester.tap(_key('head:1'));
    final tops = await _frames(tester, 'head:1');

    expect(tops.last, was - _more);
    expect(state.scroll.offset, 0);
  });

  testWidgets('with a little to scroll back the row stands still for that much, then goes up', (tester) async {
    final state = await _show(tester, const _Rows(open: 0), at: 100);
    final was = _top(tester, 'head:1');

    await tester.tap(_key('head:1'));
    final tops = await _frames(tester, 'head:1');

    expect(tops.first, was, reason: 'the first of it is taken by the list');
    expect(tops.last, _at(was - (_more - 100)));
    expect(state.scroll.offset, 0);
    for (var n = 1; n < tops.length; n++) {
      expect(tops[n], lessThanOrEqualTo(tops[n - 1]), reason: 'it never comes back down');
    }
  });

  testWidgets('what folds under the tap moves no list', (tester) async {
    final state = await _show(tester, const _Rows(), at: 100);
    final own = _top(tester, 'head:2');
    final over = _top(tester, 'head:1');

    // its own head: what folds is under the finger
    await tester.tap(_key('head:2'));
    expect(await _frames(tester, 'head:2'), everyElement(own));
    expect(state.scroll.offset, 100);

    // a row above the open one: again what folds is under the finger
    await tester.tap(_key('head:2'));
    await tester.pumpAndSettle();
    await tester.tap(_key('head:1'));
    expect(await _frames(tester, 'head:1'), everyElement(over));
    expect(state.scroll.offset, 100);
  });

  testWidgets('what folds with no tap moves no list', (tester) async {
    final state = await _show(tester, const _Rows(), at: 100);
    final was = _top(tester, 'head:3');

    // a tap that asks for nothing, and a while later the row is folded from elsewhere
    await tester.tap(_key('more:2'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    state.set(open: null);
    final tops = await _frames(tester, 'head:3');

    expect(tops.last, was - _more, reason: 'the rows under it went up, as they did before');
    expect(state.scroll.offset, 100);
  });

  testWidgets('a row put elsewhere in the list by a button in its own settings folds, and moves no list', (
    tester,
  ) async {
    final state = await _show(tester, const _Rows(), at: 100);

    await tester.tap(_key('first:2'));
    await _frames(tester, 'head:3');

    expect(state.order.take(4), [2, 0, 1, 3]);
    expect(_key('more:2'), findsNothing, reason: 'it folded, where it stands now');
    expect(state.scroll.offset, 100);
  });

  testWidgets('so does one that is put before the row that was pressed under it', (tester) async {
    final state = await _show(tester, const _Rows(), at: 340);

    await tester.tap(_key('before:5'));
    await _frames(tester, 'head:7');

    expect(state.order.take(6), [0, 1, 3, 4, 2, 5]);
    expect(_key('more:2'), findsNothing);
    expect(state.scroll.offset, 340);
  });

  testWidgets('a row that is only kept, far out of sight, moves no list as it folds', (tester) async {
    final state = await _show(tester, const _Rows(kept: true), at: 1200);
    expect(find.byKey(const ValueKey('more:2'), skipOffstage: false), findsOneWidget, reason: 'kept, and open');
    final was = _top(tester, 'head:20');

    await tester.tap(_key('head:20'));
    final tops = await _frames(tester, 'head:20');

    expect(tops, everyElement(_at(was)), reason: 'nothing above it was lost that it stood under');
    expect(state.scroll.offset, 1200);
  });

  testWidgets('a device set to reduce motion: the tapped row is where it was in the next frame', (tester) async {
    final state = await _show(tester, const _Rows(reduce: true), at: 340);
    final was = _top(tester, 'head:3');

    await tester.tap(_key('head:3'));
    await tester.pump();

    expect(_key('more:2'), findsNothing);
    expect(_key('more:3'), findsOneWidget);
    expect(_top(tester, 'head:3'), _at(was));
    expect(state.scroll.offset, _at(40));
  });

  testWidgets('settings in settings that fold together go as one, and the tapped row stands still', (tester) async {
    final state = await _show(tester, const _Rows(inner: true), at: 440);
    final was = _top(tester, 'head:3');
    expect(tester.getSize(_key('fold:2')).height, _more + 100);

    await tester.tap(_key('head:3'));
    final tops = <double>[];
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      tops.add(_top(tester, 'head:3'));
      // while the row's settings fold, the settings in them are whole: they are cut off by the one edge
      if (_key('inner:2').evaluate().isNotEmpty) {
        final inner = tester.renderObject<RenderBox>(_key('inner:2'));
        expect(inner.size.height, 100);
        expect(tester.getSize(find.ancestor(of: _key('inner:2'), matching: find.byType(Unfold)).first).height, 100);
      }
    }
    expect(tops, everyElement(_at(was)));
    expect(_key('inner:2'), findsNothing);
    expect(state.scroll.offset, _at(40));
  });

  testWidgets('settings out again before they are gone: what is in them is as it was asked to be', (tester) async {
    final state = await _show(tester, const _Rows(inner: true), at: 100);

    await tester.tap(_key('head:2')); // fold it
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_key('inner:2'), findsOneWidget, reason: 'on its way out, whole');
    await tester.tap(_key('head:2')); // and ask for it again
    await tester.pumpAndSettle();

    expect(state.open, 2);
    expect(tester.getSize(_key('fold:2')).height, _more + 100);
    expect(_key('inner:2'), findsOneWidget);
    expect(tester.getSize(_key('inner:2')).height, 100);
  });

  testWidgets('and what was put away in them is away: it only went with them while they folded', (tester) async {
    final state = await _show(tester, const _Rows(inner: true), at: 100);

    // the row is folded and what is picked in it is let go, at once (as another row is picked)
    state.set(open: null, innerOut: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getSize(_key('inner:2')).height, 100, reason: 'on its way out with the row, whole');

    // the row is asked for again before it is gone: nothing is picked in it
    state.set(open: 2);
    await tester.pumpAndSettle();

    expect(_key('more:2'), findsOneWidget);
    expect(_key('inner:2'), findsNothing);
    expect(tester.getSize(_key('fold:2')).height, _more);
  });

  testWidgets('what listens to the list is told where it stands once the row is folded', (tester) async {
    final told = <double>[];
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          told.add(n.metrics.pixels);
          return false;
        },
        child: const _Rows(),
      ),
    );
    final state = _state(tester);
    state.scroll.jumpTo(300);
    await tester.pump();
    told.clear();

    await tester.tap(_key('head:3'));
    await tester.pumpAndSettle();

    expect(state.scroll.offset, 0);
    expect(told, [0.0], reason: 'once, when it is over: the bar at the top is no longer over anything');
  });
}

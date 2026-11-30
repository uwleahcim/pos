import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/address_parts.dart';

/// A delivery's address in its parts (docs/delivery.md, "The address in its parts"): an order carries one
/// line, and a form shows it in five boxes. These tests are about reading a line into the boxes and writing
/// the boxes as a line. The boxes themselves are test/address_fields_test.dart.

AddressParts read(String line) => AddressParts.parse(line);

AddressParts parts(String street, [String unit = '', String city = '', String state = '', String zip = '']) =>
    AddressParts(street: street, unit: unit, city: city, state: state, zip: zip);

void main() {
  group('the boxes as one line', () {
    test('the street and its unit, the town, the state and the ZIP', () {
      expect(parts('12 Elm St', '', 'Winchester', 'MA', '01890').line, '12 Elm St, Winchester, MA 01890');
      expect(parts('12 Elm St', 'Apt 3B', 'Winchester', 'MA', '01890').line, '12 Elm St Apt 3B, Winchester, MA 01890');
      // a unit that is its number alone is written with a number sign; one in words as it was typed
      expect(parts('12 Elm St', '3B', 'Winchester', 'MA').line, '12 Elm St #3B, Winchester, MA');
      expect(parts('12 Elm St', 'B').line, '12 Elm St #B');
      expect(parts('12 Elm St', 'Ste 200').line, '12 Elm St Ste 200');
      expect(parts('12 Elm St', 'Apt3B').line, '12 Elm St Apt3B');
      expect(parts('12 Elm St', '2nd floor', 'Woburn').line, '12 Elm St 2nd floor, Woburn');
      expect(parts('12 Elm St', '#3B').line, '12 Elm St #3B');
    });

    test('a box left empty is left out with its comma', () {
      expect(parts('12 Elm St').line, '12 Elm St');
      expect(parts('12 Elm St', '', 'Winchester').line, '12 Elm St, Winchester');
      expect(parts('12 Elm St', '', '', 'MA').line, '12 Elm St, MA');
      expect(parts('12 Elm St', '', 'Winchester', '', '01890').line, '12 Elm St, Winchester, 01890');
      expect(parts('', '', 'Winchester', 'MA').line, 'Winchester, MA');
      expect(parts('', '', '', '', '01890').line, '01890');
    });

    test('a state by itself is no address: a form starts with the restaurant\'s own in its box', () {
      expect(parts('', '', '', 'MA').line, '');
      expect(const AddressParts().line, '');
      expect(const AddressParts().isEmpty, isTrue);
      expect(parts('', '', '', 'MA').isEmpty, isFalse);
    });
  });

  group('one line read into the boxes', () {
    test('the street, the town, the state and the ZIP stand between its commas', () {
      expect(read('12 Elm St, Winchester, MA 01890'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St, Winchester, MA'), parts('12 Elm St', '', 'Winchester', 'MA'));
      expect(read('12 Elm St, Winchester'), parts('12 Elm St', '', 'Winchester'));
      expect(read('12 Elm St, MA'), parts('12 Elm St', '', '', 'MA'));
      // a line that names no state has the one its ZIP is in (below)
      expect(read('12 Elm St, Winchester, 01890'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St, 01890-1234'), parts('12 Elm St', '', '', 'MA', '01890-1234'));
      expect(read('12 Elm St, Winchester, MA, 01890'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      // any case, any spaces, a comma too many
      expect(read('  12  elm st ,winchester ,ma  01890 ,'), parts('12 elm st', '', 'winchester', 'MA', '01890'));
    });

    test('a website\'s line with the ZIP before the town has its ZIP in the ZIP\'s box, not the unit\'s', () {
      // The owner, 2026-11-30: "shipday order addresses are showing up inncorrectly. State is left blank
      // along with zipcode while address 2 (apartment/unit) field is filled with the zipcode."
      expect(read('12 Elm St, 01890, Winchester'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St, 01890-1234, Winchester'), parts('12 Elm St', '', 'Winchester', 'MA', '01890-1234'));
      expect(read('12 Elm St, 01890, Winchester, USA'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      // a town that is named like a state is the town there
      expect(read('12 W 4th St, 10012, New York'), parts('12 W 4th St', '', 'New York', 'NY', '10012'));
      expect(read('12 Elm St, 63101, Washington'), parts('12 Elm St', '', 'Washington', 'MO', '63101'));
      // the state's two letters right after the ZIP are the state, and with the town they are both
      expect(read('12 Elm St, 01890, MA'), parts('12 Elm St', '', '', 'MA', '01890'));
      expect(read('12 Elm St, 01890, Winchester MA'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      // with a unit beside it, named or its number alone
      expect(read('12 Elm St, Apt 3B, 01890, Winchester'), parts('12 Elm St', 'Apt 3B', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St, 3B, 01890, Winchester'), parts('12 Elm St', '3B', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St #3B, 01890, Winchester'), parts('12 Elm St', '3B', 'Winchester', 'MA', '01890'));
      // a state the line names is the state, whatever the ZIP would say
      expect(read('12 Elm St, 01890, Winchester, MA'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St, 01890, Winchester, NH'), parts('12 Elm St', '', 'Winchester', 'NH', '01890'));
      // five digits between commas beside a ZIP at the end are a unit still, and three never were a ZIP
      expect(read('12 Elm St, 10001, New York, NY 10001'), parts('12 Elm St', '10001', 'New York', 'NY', '10001'));
      expect(read('12 Elm St, 100, Winchester'), parts('12 Elm St', '100', 'Winchester'));
    });

    test('the two shapes on the owner\'s screen, the state named after the town and not named', () {
      // The owner's screen, 2026-11-30 4:14 PM: a website's line "street, ZIP, town, MA" stood with its ZIP
      // in Apt / unit, MA in State and the ZIP's box empty; beside it one of another town with no state.
      expect(read('5 Oak road, 01890, Winchester, MA'), parts('5 Oak road', '', 'Winchester', 'MA', '01890'));
      expect(read('9 Pine St, 02144, Somerville'), parts('9 Pine St', '', 'Somerville', 'MA', '02144'));
      // and written the POS's way once a box is changed
      expect(read('5 Oak road, 01890, Winchester, MA').line, '5 Oak road, Winchester, MA 01890');
      expect(read('9 Pine St, 02144, Somerville').line, '9 Pine St, Somerville, MA 02144');
    });

    test('a line that names no state has the state its ZIP is in', () {
      expect(read('12 Elm St, Winchester, 01890'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St, 01890-1234'), parts('12 Elm St', '', '', 'MA', '01890-1234'));
      expect(read('12 Elm St, Nashua 03060'), parts('12 Elm St', '', 'Nashua', 'NH', '03060'));
      for (final (zip, state) in [
        ('00501', 'NY'),
        ('01001', 'MA'),
        ('02790', 'MA'),
        ('05501', 'MA'),
        ('02801', 'RI'),
        ('03031', 'NH'),
        ('03901', 'ME'),
        ('05001', 'VT'),
        ('05901', 'VT'),
        ('06001', 'CT'),
        ('07001', 'NJ'),
        ('10001', 'NY'),
        ('14901', 'NY'),
        ('15001', 'PA'),
        ('19601', 'PA'),
        ('19701', 'DE'),
        ('20001', 'DC'),
        ('20101', 'VA'),
        ('20601', 'MD'),
        ('21901', 'MD'),
        ('22001', 'VA'),
        ('24601', 'VA'),
        ('24701', 'WV'),
        ('26801', 'WV'),
        ('27001', 'NC'),
        ('29001', 'SC'),
        ('30001', 'GA'),
        ('39801', 'GA'),
        ('32001', 'FL'),
        ('34901', 'FL'),
        ('35001', 'AL'),
        ('37001', 'TN'),
        ('38601', 'MS'),
        ('40001', 'KY'),
        ('43001', 'OH'),
        ('46001', 'IN'),
        ('48001', 'MI'),
        ('50001', 'IA'),
        ('53001', 'WI'),
        ('55001', 'MN'),
        ('57001', 'SD'),
        ('58001', 'ND'),
        ('59001', 'MT'),
        ('60001', 'IL'),
        ('63001', 'MO'),
        ('66001', 'KS'),
        ('68001', 'NE'),
        ('70001', 'LA'),
        ('71601', 'AR'),
        ('73001', 'OK'),
        ('73301', 'TX'),
        ('75001', 'TX'),
        ('88501', 'TX'),
        ('80001', 'CO'),
        ('82001', 'WY'),
        ('83201', 'ID'),
        ('84001', 'UT'),
        ('85001', 'AZ'),
        ('87001', 'NM'),
        ('89001', 'NV'),
        ('90001', 'CA'),
        ('96101', 'CA'),
        ('96701', 'HI'),
        ('97001', 'OR'),
        ('98001', 'WA'),
        ('99401', 'WA'),
        ('99501', 'AK'),
      ]) {
        expect(read('12 Elm St, Springfield, $zip').state, state, reason: zip);
      }
      // a ZIP of no state (the forces' mail, the islands, a number nobody has) names none
      for (final zip in ['09001', '34001', '96201', '00601', '00801', '96901', '00001', '71501']) {
        expect(read('12 Elm St, Springfield, $zip'), parts('12 Elm St', '', 'Springfield', '', zip), reason: zip);
      }
    });

    test('the town and the state with no comma between them, and a state spelled out', () {
      expect(read('12 Elm St, Winchester MA 01890'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St, Winchester Ma'), parts('12 Elm St', '', 'Winchester', 'MA'));
      expect(read('12 Elm St, North Reading MA'), parts('12 Elm St', '', 'North Reading', 'MA'));
      // as Mapbox writes it, and a state of two words
      expect(read('12 Elm St, Winchester, Massachusetts 01890'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St, Winchester Massachusetts 01890'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      expect(read('9 Main St, Salem, New Hampshire 03079'), parts('9 Main St', '', 'Salem', 'NH', '03079'));
      expect(read('9 Main St, Salem New Hampshire 03079'), parts('9 Main St', '', 'Salem', 'NH', '03079'));
      expect(read('12 Elm St, Winchester, Massachusetts'), parts('12 Elm St', '', 'Winchester', 'MA'));
      // a state's name alone after one comma could as well be a town
      expect(read('12 W 4th St, New York'), parts('12 W 4th St', '', 'New York'));
      expect(read('12 W 4th St, New York, NY 10012'), parts('12 W 4th St', '', 'New York', 'NY', '10012'));
    });

    test('a country at the end is left off', () {
      for (final country in ['USA', 'United States', 'US', 'U.S.A.']) {
        expect(read('12 Elm St, Winchester, MA 01890, $country'), parts('12 Elm St', '', 'Winchester', 'MA', '01890'));
      }
      expect(read('12 Elm St, Winchester, MA, USA'), parts('12 Elm St', '', 'Winchester', 'MA'));
    });

    test('a unit is told apart where it is named', () {
      expect(read('12 Elm St Apt 3B, Winchester, MA 01890'), parts('12 Elm St', 'Apt 3B', 'Winchester', 'MA', '01890'));
      expect(read('12 Elm St #3B, Winchester, MA'), parts('12 Elm St', '3B', 'Winchester', 'MA'));
      expect(read('12 Elm St # 3, Winchester'), parts('12 Elm St', '3', 'Winchester'));
      expect(read('12 Elm St, Apt 3B, Winchester, MA'), parts('12 Elm St', 'Apt 3B', 'Winchester', 'MA'));
      expect(read('12 Elm St, #3B, Winchester'), parts('12 Elm St', '3B', 'Winchester'));
      expect(read('12 Elm St, 3B, Winchester'), parts('12 Elm St', '3B', 'Winchester'));
      expect(read('12 Elm St, Apt 3B'), parts('12 Elm St', 'Apt 3B'));
      expect(read('12 Elm St, Winchester, Apt 3B'), parts('12 Elm St', 'Apt 3B', 'Winchester'));
      expect(read('4 Oak Rd Apt 12, Woburn'), parts('4 Oak Rd', 'Apt 12', 'Woburn'));
      expect(read('4 Oak Rd unit B'), parts('4 Oak Rd', 'unit B'));
      expect(read('100 Main St Ste. 200, Woburn'), parts('100 Main St', 'Ste. 200', 'Woburn'));
      expect(read('100 Main St Floor 2'), parts('100 Main St', 'Floor 2'));
      expect(read('100 Main St Apt3B'), parts('100 Main St', 'Apt3B'));
    });

    test('a street that only looks like one keeps its words', () {
      expect(read('12 Unit Rd, Woburn'), parts('12 Unit Rd', '', 'Woburn'));
      expect(read('12 Floor St'), parts('12 Floor St'));
      expect(read('12 Phelps St, Florence, MA'), parts('12 Phelps St', '', 'Florence', 'MA'));
      expect(read('12 Elm St 2nd Floor, Woburn'), parts('12 Elm St 2nd Floor', '', 'Woburn'));
      // what stands between commas and is no unit stays with the street, as it was written
      expect(read('12 Elm St, side door, Winchester, MA'), parts('12 Elm St, side door', '', 'Winchester', 'MA'));
    });

    test('a line with no comma is a street and nothing else', () {
      expect(read('12 Elm St'), parts('12 Elm St'));
      expect(read('12 Elm Ct'), parts('12 Elm Ct')); // a court, not Connecticut
      expect(read('12 Elm St Winchester MA 01890'), parts('12 Elm St Winchester MA 01890'));
      expect(read('Winchester'), parts('Winchester'));
      expect(read('01890'), parts('01890'));
      expect(read(''), const AddressParts());
      expect(read('  ,  , '), const AddressParts());
    });

    test('what was read says the same address again, and reads the same again', () {
      const written = [
        '12 Elm St, Winchester, MA 01890',
        '12 Elm St, Winchester, MA',
        '12 Elm St, Winchester',
        '12 Elm St',
        '12 Elm St #3B, Winchester, MA 01890',
        '12 Elm St Apt 3B, Winchester, MA 01890',
        '4 Oak Rd Apt 12, Woburn',
        '12 Elm St, side door, Winchester, MA',
        '12 Elm St Winchester MA 01890',
        '12 Elm St, 09001', // a ZIP that is in no state
        '120 Elmwood Ave, Woburn',
        '5 Broadway, New York, NY 10004',
      ];
      for (final line in written) {
        expect(read(line).line, line, reason: line);
      }
      // a line written another way says the same address in the one way, and that reads the same
      const loose = [
        '12 elm st,winchester ,ma 01890',
        '12 Elm St, Apt 3B, Winchester, Massachusetts 01890, USA',
        '12 Elm St, Winchester MA',
        'Winchester, 12 Elm St',
        '12 Elm St, Winchester, Apt 3B',
        '100 Main St Ste. 200, Woburn',
        '12 W 4th St, New York',
        '12 Elm St, 01890', // said again with the state its ZIP is in
        '12 Elm St, 01890, Winchester',
        '12 Elm St, Apt 3B, 01890, Winchester',
      ];
      expect(read('12 Elm St, 01890').line, '12 Elm St, MA 01890');
      expect(read('12 Elm St, 01890, Winchester').line, '12 Elm St, Winchester, MA 01890');
      for (final line in [...written, ...loose]) {
        final once = read(line);
        expect(read(once.line), once, reason: line);
      }
    });
  });

  group('what the hub says of a line\'s parts', () {
    test('each part on one line; a state by its two letters and a ZIP that is one', () {
      expect(
        AddressParts.of(const {
          'street': ' 12  Elm St ',
          'unit': '#3B',
          'city': 'Winchester',
          'state': 'ma',
          'zip': '01890',
        }),
        parts('12 Elm St', '3B', 'Winchester', 'MA', '01890'),
      );
      expect(
        AddressParts.of(const {'street': '12 Elm St', 'city': 7, 'state': 'Mass', 'zip': '1890'}),
        parts('12 Elm St'),
      );
      expect(AddressParts.of(const {'street': '12 Elm St'}), parts('12 Elm St'));
    });

    test('parts that name no street are none', () {
      for (final odd in <Object?>[
        null,
        'parts',
        const <String, dynamic>{},
        const {'city': 'Winchester'},
        const {'street': ' '},
      ]) {
        expect(AddressParts.of(odd), isNull, reason: '$odd');
      }
    });
  });

  test('the state a form starts on is the one the restaurant\'s own address names', () {
    expect(AddressParts.stateOf('1 Restaurant Row, Winchester, MA'), 'MA');
    expect(AddressParts.stateOf('1 Restaurant Row, Winchester, MA 01890'), 'MA');
    expect(AddressParts.stateOf('1 Restaurant Row Winchester ma 01890'), 'MA');
    expect(AddressParts.stateOf('1 Restaurant Row, Winchester'), '');
    expect(AddressParts.stateOf('1 Elm Ct'), '');
    expect(AddressParts.stateOf(''), '');
  });
}

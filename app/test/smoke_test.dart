import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/main.dart';

void main() {
  testWidgets('app shows its title', (tester) async {
    await tester.pumpWidget(const MuslimTravellerApp());
    expect(find.text('Muslim Traveller'), findsOneWidget);
  });
}

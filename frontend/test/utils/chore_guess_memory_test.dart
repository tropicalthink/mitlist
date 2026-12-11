import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/chore_guess_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const zones = ['Kitchen', 'Bathroom'];

  test('a known chore suggests its rhythm and the household zone for its room',
      () {
    final s = ChoreGuessMemory().suggest('Clean the oven', zones);
    expect(s.kind?.id, 'oven');
    expect((s.frequency, s.interval, s.zone), ('monthly', 1, 'Kitchen'));
  });

  test('a name it does not know suggests nothing', () {
    final s = ChoreGuessMemory().suggest('Call the landlord', zones);
    expect(s.kind, isNull);
    expect(s.frequency, isNull);
    expect(s.zone, isNull);
  });

  test('no zone is suggested that the household does not have', () {
    expect(ChoreGuessMemory().suggest('Clean the oven', const []).zone, isNull);
  });

  test('a correction is what the household gets next time, kept per household',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final memory = ChoreGuessMemory()
      ..learn('Clean the oven',
          frequency: 'weekly', interval: 2, zone: 'Kitchen', zones: zones);
    await memory.save(prefs, 'home-a');

    final again = await ChoreGuessMemory.load(prefs, 'home-a');
    final s = again.suggest('Backofen putzen', zones);
    expect((s.frequency, s.interval, s.zone), ('weekly', 2, 'Kitchen'));

    final other = await ChoreGuessMemory.load(prefs, 'home-b');
    expect(other.suggest('Clean the oven', zones).frequency, 'monthly');
  });

  test('saving the catalog\'s own answer forgets an earlier correction', () {
    final memory = ChoreGuessMemory()
      ..learn('Clean the oven',
          frequency: 'weekly', interval: 1, zone: null, zones: zones)
      ..learn('Clean the oven',
          frequency: 'monthly', interval: 1, zone: 'Kitchen', zones: zones);
    final s = memory.suggest('Clean the oven', zones);
    expect((s.frequency, s.zone), ('monthly', 'Kitchen'));
  });

  test('taking the zone off is remembered as no zone', () {
    final memory = ChoreGuessMemory()
      ..learn('Clean the oven',
          frequency: 'monthly', interval: 1, zone: null, zones: zones);
    expect(memory.suggest('Clean the oven', zones).zone, isNull);
  });
}

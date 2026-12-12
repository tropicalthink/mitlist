/// A named part of a big household, a floor or a kitchen (plans/064).
/// [memberIds] are the people in it who live in the household now.
class HouseholdSection {
  const HouseholdSection({
    required this.id,
    required this.name,
    required this.memberIds,
    required this.listIds,
  });

  final String id;
  final String name;
  final List<String> memberIds;
  final List<String> listIds;

  factory HouseholdSection.fromJson(Map<String, dynamic> json) =>
      HouseholdSection(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        memberIds: ((json['member_ids'] as List?) ?? const [])
            .whereType<String>()
            .toList(growable: false),
        listIds: ((json['list_ids'] as List?) ?? const [])
            .whereType<String>()
            .toList(growable: false),
      );
}

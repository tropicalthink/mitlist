/// "That was me" (D-83, plans/071): someone who came back says a lost guest
/// account in the household was them; a housemate confirms, or in a
/// household of only the two it completes after a day. Any use of the app by
/// the guest cancels it.
class MemberClaim {
  const MemberClaim({
    required this.guestId,
    required this.claimerId,
    required this.createdAt,
    required this.lapsesAt,
    this.completesAt,
    this.canConfirm = false,
    this.canRefuse = false,
    this.canWithdraw = false,
  });

  final String guestId;
  final String claimerId;
  final DateTime createdAt;

  /// When it ends unanswered.
  final DateTime lapsesAt;

  /// In a household of only the two: when it completes on its own. Null
  /// while it waits for a housemate.
  final DateTime? completesAt;

  /// What the reader may do: say yes (a housemate), say no (anyone but the
  /// claimer), or take it back (the claimer).
  final bool canConfirm;
  final bool canRefuse;
  final bool canWithdraw;

  factory MemberClaim.fromJson(Map<String, dynamic> json) => MemberClaim(
        guestId: json['guest_id'] as String,
        claimerId: json['claimer_id'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        lapsesAt: DateTime.parse(json['lapses_at'] as String),
        completesAt: json['completes_at'] is String
            ? DateTime.parse(json['completes_at'] as String)
            : null,
        canConfirm: json['can_confirm'] == true,
        canRefuse: json['can_refuse'] == true,
        canWithdraw: json['can_withdraw'] == true,
      );
}

/// GET /groups/{id}/claims: the open claims, and the guests the reader may
/// say were them.
class MemberClaims {
  const MemberClaims({this.claims = const [], this.claimable = const {}});

  final List<MemberClaim> claims;
  final Set<String> claimable;

  /// The open claim on [guestId], if any.
  MemberClaim? on(String guestId) {
    for (final c in claims) {
      if (c.guestId == guestId) return c;
    }
    return null;
  }

  factory MemberClaims.fromJson(Map<String, dynamic> json) => MemberClaims(
        claims: [
          for (final c in (json['claims'] as List? ?? const []))
            if (c is Map<String, dynamic>) MemberClaim.fromJson(c),
        ],
        claimable: {
          for (final id in (json['claimable'] as List? ?? const []))
            if (id is String) id,
        },
      );
}

/// What a merge would move (GET /groups/{id}/members/{guest}/claim): counts,
/// the guest's balance in the household's currency (positive: owed to them),
/// and the move-in day the claimer keeps.
class MemberClaimPreview {
  const MemberClaimPreview({
    required this.guestId,
    required this.claimerId,
    this.items = 0,
    this.expenses = 0,
    this.choreTurns = 0,
    this.recipes = 0,
    this.notes = 0,
    this.balance = 0,
    this.currency = '',
    this.movedInAt,
    this.completesAt,
  });

  final String guestId;
  final String claimerId;
  final int items;
  final int expenses;
  final int choreTurns;
  final int recipes;
  final int notes;
  final int balance;
  final String currency;
  final DateTime? movedInAt;
  final DateTime? completesAt;

  bool get movesNothing => items + expenses + choreTurns + recipes + notes == 0;

  factory MemberClaimPreview.fromJson(Map<String, dynamic> json) {
    int n(String key) => (json[key] as num?)?.toInt() ?? 0;
    DateTime? day(String key) =>
        json[key] is String ? DateTime.tryParse(json[key] as String) : null;
    return MemberClaimPreview(
      guestId: json['guest_id'] as String? ?? '',
      claimerId: json['claimer_id'] as String? ?? '',
      items: n('items'),
      expenses: n('expenses'),
      choreTurns: n('chore_turns'),
      recipes: n('recipes'),
      notes: n('notes'),
      balance: n('balance'),
      currency: json['currency'] as String? ?? '',
      movedInAt: day('moved_in_at'),
      completesAt: day('completes_at'),
    );
  }
}

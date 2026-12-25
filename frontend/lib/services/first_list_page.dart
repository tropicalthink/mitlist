import 'dart:convert';

import 'package:flutter/services.dart' show TextSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'first_list_page_stub.dart'
    if (dart.library.js_interop) 'first_list_page_web.dart';

/// The first list drawn in HTML before the app was there (web/first_list.js):
/// the same screen as ColdStartScreen, which takes over from it. Null outside
/// a browser and wherever the app opens on something else.
final firstListPageProvider =
    Provider<FirstListPage?>((ref) => openFirstListPage());

abstract interface class FirstListPage {
  /// What is on it now; null once it is gone.
  FirstListState? get state;

  /// Calls [changed] with every change a person makes on it. The one marked
  /// [FirstListState.last] says the app goes on from there.
  void listen(void Function(FirstListState state) changed);

  /// The app shows the same behind it. The page gives way in the next pause,
  /// not in the middle of a word or a tap.
  void ready();

  /// Takes the page away, once the app's own field has the focus if the
  /// page's had it.
  Future<void> leave();
}

/// The first list as a person left it on the page.
class FirstListState {
  const FirstListState({
    this.lines = const [],
    this.ticked = const {},
    this.text = '',
    this.selection = const TextSelection.collapsed(offset: -1),
    this.focused = false,
    this.back = false,
    this.edit,
    this.act,
    this.last = false,
  });

  factory FirstListState.read(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    int? place(Object? n) => (n as num?)?.toInt();
    final text = data['text'] as String;
    return FirstListState(
      lines: (data['lines'] as List).cast<String>(),
      ticked: {for (final i in data['ticked'] as List) place(i)!},
      text: text,
      selection: TextSelection(
        baseOffset: place(data['from'])!.clamp(0, text.length),
        extentOffset: place(data['to'])!.clamp(0, text.length),
      ),
      focused: data['focused'] == true,
      back: data['back'] == true,
      edit: place(data['edit']),
      act: switch (data['act']) {
        'invite' => FirstListAct.invite,
        'signin' => FirstListAct.signIn,
        _ => null,
      },
      last: data['last'] == true,
    );
  }

  final List<String> lines;
  final Set<int> ticked;

  /// What is still in the add line.
  final String text;
  final TextSelection selection;

  /// The add line has the keyboard.
  final bool focused;

  /// The back arrow was tapped.
  final bool back;

  /// The line whose words were tapped last.
  final int? edit;

  /// What the app is asked to open.
  final FirstListAct? act;
  final bool last;
}

enum FirstListAct { invite, signIn }

/// What the page asked the server at [api] while the app was on its way, so
/// the app need not ask again before its first screen: the answer to
/// `/oauth/providers`. Given once; null when the page did not ask, or asked
/// another server.
Map<String, dynamic>? takeFirstAnswer(String api) {
  final answer = _takenAnswer ? null : pageAnswer(api);
  if (answer != null) _takenAnswer = true;
  return answer;
}

/// Whether the page has just heard that this browser has no session at [api].
/// Said once.
bool takeSignedOut(String api) {
  if (_takenSignedOut || pageAnswer(api) == null) return false;
  return _takenSignedOut = true;
}

bool _takenAnswer = false;
bool _takenSignedOut = false;

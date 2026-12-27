import 'package:flutter/widgets.dart';

import 'first/first_words.dart';

FirstWords firstWordsOf(BuildContext context) => maybeFirstWordsOf(context)!;

FirstWords? maybeFirstWordsOf(BuildContext context) =>
    Localizations.of<FirstWords>(context, FirstWords);

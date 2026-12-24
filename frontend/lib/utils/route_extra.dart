/// What a page was opened with, when it is still that. In a browser it is not
/// after Back and Forward: the history keeps text only, so a page gets its
/// `extra` back as plain JSON or not at all, and loads its own data.
T? extraAs<T extends Object>(Object? extra) => extra is T ? extra : null;

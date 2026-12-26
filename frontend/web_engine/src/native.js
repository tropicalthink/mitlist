/// What Flutter lets go of by hand, as if it lay in WebAssembly's memory. Here the
/// browser sees to that, and a thing only remembers that it was told.
export class Native {
  delete() { this.gone = true; }
  isDeleted() { return this.gone === true; }
}

# How mitlist reads

A photo of a receipt, a handwritten list or a recipe is read on your phone or in your browser, never on a server. So are the words you type. This is what does it, and how well.

## The scanner

Three small models, 6.6 MB together: one finds the lines of print, one finds the lines of handwriting, and one reads them letter by letter. They started as [PP-OCRv6](https://github.com/PaddlePaddle/PaddleOCR) by PaddlePaddle. We kept only the Latin letters, stored each weight in one byte and trained the reader further on handwriting. Averaging our reader with the original turned out better than either one.

The first scanner was 43 MB and ran on phones only. This one is the same everywhere. A browser fetches it with the first scan, about 11 MB with its runtime, and can then scan without a connection.

### It reads with your shopping in mind

A handwritten word is often unreadable by itself. So for every letter the model says how likely each reading is, and mitlist weighs that against what people write on lists: first the things your household buys, then the names of things in five languages, then any word at all. Amounts and units have a small grammar of their own.

When it isn't sure, it says so: the line comes first in the check, beside its piece of the photo, with the likely readings to tap.

### How well it reads

On photos we never tuned it on:

| | First scanner | Now |
| --- | --- | --- |
| Receipt lines right (110 receipts, 1,005 lines) | 80% | **89%** |
| Handwritten items right, new household (63 lists, 582 items) | 24% | **48%** |
| Handwritten items right, some months in | 32% | **68%** |
| Handwritten items it was sure of and got wrong, new household | 178 | **9** |

"Some months in" is simulated: the household already knows about three in four things on the list. An item only counts as right when its name, amount and unit all are.

### Where it is weak

- Rough handwriting. Half right means you will correct lines on a messy list.
- Handwriting in French, Spanish and Dutch is unmeasured. We found almost no freely licensed photos to test with.
- Recipes. On the six photos we kept aside, it found about half of the ingredients.

[All results, and how to run them](../frontend/test/fixtures/scan_bar/README.md). The receipts can be downloaded with a script there; the 63 lists are not in this repository.

## The words

Type "oat milk" and mitlist knows what it is from a list of names in English, German, French, Spanish and Dutch. For a word nobody listed, a model of just under 1 MB says what kind of thing it is, so it gets a fitting picture and aisle, or that it is nothing to buy. When it is unsure it says nothing.

What your household teaches it comes before both. Correct a word once and it stays corrected, for everyone you live with.

## Trained on

The scanner's reader: [GNHK](https://github.com/GoodNotes/GNHK-dataset) and [ScaDS.AI German handwriting](https://doi.org/10.5281/zenodo.18301532), both CC BY 4.0, and lines we drew ourselves. No photos, lists or names of anyone who uses mitlist.

## Look inside

| | |
| --- | --- |
| [The models](../frontend/assets/models/scan) | with their licences and credits |
| [The engine](../frontend/lib/services/scan) | plain Dart, the same code on phones and in browsers |
| [Training the reader](../frontend/tool/scan_train/README.md) | including what didn't work |
| [The words and their model](../intelligence/README.md) | names in five languages, and how to add one |

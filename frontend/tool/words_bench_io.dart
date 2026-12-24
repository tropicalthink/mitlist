import 'dart:io';
import 'dart:typed_data';

ByteData benchData() =>
    File('assets/words/model.bin').readAsBytesSync().buffer.asByteData();

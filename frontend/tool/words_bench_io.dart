import 'dart:io';
import 'dart:typed_data';

(String, ByteData) benchData() => (
      File('assets/words/names.tsv').readAsStringSync(),
      File('assets/words/model.bin').readAsBytesSync().buffer.asByteData()
    );

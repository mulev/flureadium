/// The inclusive byte span a `Range: bytes=start-end` request header asks for
/// out of [total] bytes, clamped to the content. Null when [header] is not a
/// byte range, so the caller answers with the whole body and a 200.
///
/// Readium and AVFoundation both read HTTP resources by range, so every
/// loopback fixture server answers ranges the way a real host does.
({int start, int end})? parseByteRange(String? header, int total) {
  if (header == null || !header.startsWith('bytes=')) return null;
  final spec = header.substring('bytes='.length).split('-');
  var start = int.tryParse(spec[0]) ?? 0;
  var end = total - 1;
  if (spec.length > 1 && spec[1].isNotEmpty) {
    end = int.tryParse(spec[1]) ?? end;
  }
  start = start.clamp(0, total - 1);
  end = end.clamp(start, total - 1);
  return (start: start, end: end);
}

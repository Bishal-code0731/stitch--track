const _ones = [
  '',
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
  'eleven',
  'twelve',
  'thirteen',
  'fourteen',
  'fifteen',
  'sixteen',
  'seventeen',
  'eighteen',
  'nineteen',
];
const _tens = [
  '',
  '',
  'twenty',
  'thirty',
  'forty',
  'fifty',
  'sixty',
  'seventy',
  'eighty',
  'ninety',
];

String _below1000(int n) {
  final parts = <String>[];
  if (n >= 100) {
    parts.add('${_ones[n ~/ 100]} hundred');
    n %= 100;
  }
  if (n >= 20) {
    parts.add(
      n % 10 == 0 ? _tens[n ~/ 10] : '${_tens[n ~/ 10]}-${_ones[n % 10]}',
    );
  } else if (n > 0) {
    parts.add(_ones[n]);
  }
  return parts.join(' ');
}

/// English words for a rupee amount, e.g. `5345` → `Five thousand three hundred forty-five rupees` (paisa dropped).
String amountInWordsEn(num amount) {
  var n = amount.abs().round();
  if (n == 0) return 'Zero rupees';
  const scales = [
    (1000000000, 'billion'),
    (1000000, 'million'),
    (1000, 'thousand'),
  ];
  final parts = <String>[];
  for (final (size, word) in scales) {
    if (n >= size) {
      parts.add('${_below1000(n ~/ size)} $word');
      n %= size;
    }
  }
  if (n > 0) parts.add(_below1000(n));
  final s = '${parts.join(' ')} rupees';
  return s[0].toUpperCase() + s.substring(1);
}

/// Pure-Dart spoken Hindi normalizer for numbers, times, dates, percentages,
/// currency amounts, phone numbers, and measurements.
library;

class HindiNumberNormalizer {
  const HindiNumberNormalizer._();

  static const List<String> _zeroTo99 = [
    'शून्य', 'एक', 'दो', 'तीन', 'चार', 'पाँच', 'छह', 'सात', 'आठ', 'नौ',
    'दस', 'ग्यारह', 'बारह', 'तेरह', 'चौदह', 'पंद्रह', 'सोलह', 'सत्रह', 'अठारह', 'उन्नीस',
    'बीस', 'इक्कीस', 'बाईस', 'तेईस', 'चौबीस', 'पच्चीस', 'छब्बीस', 'सत्ताईस', 'अट्ठाईस', 'उनतीस',
    'तीस', 'इकतीस', 'बत्तीस', 'तैंतीस', 'चौंतीस', 'पैंतीस', 'छत्तीस', 'सैंतीस', 'अड़तीस', 'उनतालीस',
    'चालीस', 'इकतालीस', 'बयालीस', 'तैंतालीस', 'चवालीस', 'पैंतालीस', 'छियालीस', 'सैंतालीस', 'अड़तालीस', 'उनचास',
    'पचास', 'इक्यावन', 'बावन', 'तिरेपन', 'चौवन', 'पचपन', 'छप्पन', 'सत्तावन', 'अट्ठावन', 'उनसठ',
    'साठ', 'इकसठ', 'बासठ', 'तिरेसठ', 'चौंसठ', 'पैंसठ', 'छियासठ', 'सड़सठ', 'अड़सठ', 'उनहत्तर',
    'सत्तर', 'इकहत्तर', 'बहत्तर', 'तिहत्तर', 'चौहत्तर', 'पचहत्तर', 'छिहत्तर', 'सतहत्तर', 'अठहत्तर', 'उनासी',
    'अस्सी', 'इक्यासी', 'बयासी', 'तिरासी', 'चौरासी', 'पचासी', 'छियासी', 'सत्तासी', 'अट्ठासी', 'नवासी',
    'नब्बे', 'इक्यानवे', 'बानवे', 'तिरानवे', 'चौरानवे', 'पचानवे', 'छियानवे', 'सत्तानवे', 'अट्ठानवे', 'निन्यानवे',
  ];

  static const Map<int, String> _months = {
    1: 'जनवरी',
    2: 'फरवरी',
    3: 'मार्च',
    4: 'अप्रैल',
    5: 'मई',
    6: 'जून',
    7: 'जुलाई',
    8: 'अगस्त',
    9: 'सितंबर',
    10: 'अक्टूबर',
    11: 'नवंबर',
    12: 'दिसंबर',
  };

  static String integerToHindi(int n) {
    if (n < 0) return 'माइनस ${integerToHindi(-n)}';
    if (n < 100) return _zeroTo99[n];
    if (n < 1000) {
      final h = n ~/ 100;
      final rem = n % 100;
      return rem == 0
          ? '${_zeroTo99[h]} सौ'
          : '${_zeroTo99[h]} सौ ${integerToHindi(rem)}';
    }
    if (n < 100000) {
      final th = n ~/ 1000;
      final rem = n % 1000;
      return rem == 0
          ? '${integerToHindi(th)} हजार'
          : '${integerToHindi(th)} हजार ${integerToHindi(rem)}';
    }
    return digitsToHindi(n.toString());
  }

  static String digitsToHindi(String digits) {
    final out = <String>[];
    for (var i = 0; i < digits.length; i++) {
      final code = digits.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        out.add(_zeroTo99[code - 48]);
      }
    }
    return out.join(' ');
  }

  static String normalize(String input) {
    if (input.trim().isEmpty) return input;
    var text = input;

    // 1. Phone numbers (10+ digits)
    text = text.replaceAllMapped(
      RegExp(r'(?<!\w)(?:\+91[\s-]?)?([6-9]\d{4}[\s-]?\d{5}|\d{10})(?!\w)'),
      (m) {
        final digits = m.group(0)!.replaceAll(RegExp(r'\D'), '');
        return digits.length >= 10 ? digitsToHindi(digits) : m.group(0)!;
      },
    );

    // 2. Dates: DD/MM/YYYY or DD-MM-YYYY
    text = text.replaceAllMapped(
      RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{4})\b'),
      (m) {
        final day = int.tryParse(m.group(1)!);
        final month = int.tryParse(m.group(2)!);
        final year = int.tryParse(m.group(3)!);
        if (day == null ||
            month == null ||
            year == null ||
            day < 1 ||
            day > 31 ||
            month < 1 ||
            month > 12) {
          return m.group(0)!;
        }
        return '${_months[month]} ${integerToHindi(day)} ${integerToHindi(year)}';
      },
    );

    // 3. Times: "6:30 AM", "7 PM", "6:30"
    text = text.replaceAllMapped(
      RegExp(
        r'\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?\b',
        caseSensitive: false,
      ),
      (m) {
        final hourRaw = int.tryParse(m.group(1)!);
        final minStr = m.group(2);
        final meridiem = m.group(3)?.toLowerCase().replaceAll('.', '');
        if (minStr == null && meridiem == null) return m.group(0)!;
        final minute = minStr != null ? int.tryParse(minStr) : 0;
        if (hourRaw == null ||
            minute == null ||
            hourRaw < 0 ||
            hourRaw > 23 ||
            minute < 0 ||
            minute > 59) {
          return m.group(0)!;
        }
        final period = _hindiPeriodForTime(hourRaw, meridiem);
        final displayHour =
            hourRaw == 0 ? 12 : (hourRaw > 12 ? hourRaw - 12 : hourRaw);
        final hHindi = integerToHindi(displayHour);
        final core = minute == 0
            ? '$hHindi बजे'
            : '$hHindi ${integerToHindi(minute)}';
        return period.isEmpty ? core : '$period $core';
      },
    );

    // 4. Currency: ₹500, Rs. 500, 500 rupees
    text = text.replaceAllMapped(
      RegExp(r'(?:₹|Rs\.?\s*)(\d+(?:,\d{3})*)(?!\d)', caseSensitive: false),
      (m) {
        final val = int.tryParse(m.group(1)!.replaceAll(',', ''));
        return val == null ? m.group(0)! : '${integerToHindi(val)} रुपये';
      },
    );
    text = text.replaceAllMapped(
      RegExp(r'\b(\d+)\s*(?:rupees|rupee|inr)\b', caseSensitive: false),
      (m) {
        final val = int.tryParse(m.group(1)!);
        return val == null ? m.group(0)! : '${integerToHindi(val)} रुपये';
      },
    );

    // 5. Percentages: "20%", "20 percent"
    text = text.replaceAllMapped(
      RegExp(r'\b(\d+)(?:\s*%|\s+percent\b)', caseSensitive: false),
      (m) {
        final val = int.tryParse(m.group(1)!);
        return val == null ? m.group(0)! : '${integerToHindi(val)} प्रतिशत';
      },
    );

    // 6. Measurements
    text = text.replaceAllMapped(
      RegExp(
        r'\b(\d+)\s*(km|kg|g|mg|ml|cm|°c|mins|min|hrs|hr)\b',
        caseSensitive: false,
      ),
      (m) {
        final val = int.tryParse(m.group(1)!);
        if (val == null) return m.group(0)!;
        const unitMap = {
          'km': 'किलोमीटर',
          'kg': 'किलोग्राम',
          'g': 'ग्राम',
          'mg': 'मिलीग्राम',
          'ml': 'मिलीलीटर',
          'cm': 'सेंटीमीटर',
          '°c': 'डिग्री सेल्सियस',
          'min': 'मिनट',
          'mins': 'मिनट',
          'hr': 'घंटे',
          'hrs': 'घंटे',
        };
        final u = unitMap[m.group(2)!.toLowerCase()];
        return u == null ? m.group(0)! : '${integerToHindi(val)} $u';
      },
    );

    // 7. Standalone integers (skip decimals / hex)
    text = text.replaceAllMapped(
      RegExp(r'(?<![\w.])(\d{1,5})(?![\w.])'),
      (m) {
        final val = int.tryParse(m.group(1)!);
        return val == null ? m.group(0)! : integerToHindi(val);
      },
    );

    return text;
  }

  static String _hindiPeriodForTime(int hourRaw, String? meridiem) {
    if (meridiem == 'am') return hourRaw == 12 ? 'रात' : 'सुबह';
    if (meridiem == 'pm') {
      if (hourRaw == 12 || hourRaw <= 3) return 'दोपहर';
      if (hourRaw <= 7) return 'शाम';
      return 'रात';
    }
    return '';
  }
}

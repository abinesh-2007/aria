/// Pure-Dart spoken Tamil normalizer for numbers, times, dates, percentages,
/// currency amounts, phone numbers, and measurements.
///
/// Designed for TTS speech preparation only — never mutates displayed chat text
/// or underlying structured action values.
library;

class TamilNumberNormalizer {
  const TamilNumberNormalizer._();

  static const List<String> _units = [
    'பூஜ்ஜியம்',
    'ஒன்று',
    'இரண்டு',
    'மூன்று',
    'நான்கு',
    'ஐந்து',
    'ஆறு',
    'ஏழு',
    'எட்டு',
    'ஒன்பது',
    'பத்து',
    'பதினொன்று',
    'பன்னிரண்டு',
    'பதிமூன்று',
    'பதினான்கு',
    'பதினைந்து',
    'பதினாறு',
    'பதினேழு',
    'பதினெட்டு',
    'பத்தொன்பது',
  ];

  static const List<String> _tens = [
    '',
    'பத்து',
    'இருபது',
    'முப்பது',
    'நாற்பது',
    'ஐம்பது',
    'அறுபது',
    'எழுபது',
    'எண்பது',
    'தொண்ணூறு',
  ];

  static const List<String> _tensPrefix = [
    '',
    'பதி',
    'இருபத்து',
    'முப்பத்து',
    'நாற்பத்து',
    'ஐம்பத்து',
    'அறுபத்து',
    'எழுபத்து',
    'எண்பத்து',
    'தொண்ணூற்று',
  ];

  static const List<String> _hundreds = [
    '',
    'நூறு',
    'இருநூறு',
    'முந்நூறு',
    'நானூறு',
    'ஐந்நூறு',
    'அறுநூறு',
    'எழுநூறு',
    'எண்ணூறு',
    'தொள்ளாயிரம்',
  ];

  static const List<String> _hundredsPrefix = [
    '',
    'நூற்று',
    'இருநூற்று',
    'முந்நூற்று',
    'நானூற்று',
    'ஐந்நூற்று',
    'அறுநூற்று',
    'எழுநூற்று',
    'எண்ணூற்று',
    'தொள்ளாயிரத்து',
  ];

  static const Map<int, String> _months = {
    1: 'ஜனவரி',
    2: 'பிப்ரவரி',
    3: 'மார்ச்',
    4: 'ஏப்ரல்',
    5: 'மே',
    6: 'ஜூன்',
    7: 'ஜூலை',
    8: 'ஆகஸ்ட்',
    9: 'செப்டம்பர்',
    10: 'அக்டோபர்',
    11: 'நவம்பர்',
    12: 'டிசம்பர்',
  };

  static const Map<String, String> _monthNames = {
    'jan': 'ஜனவரி',
    'january': 'ஜனவரி',
    'feb': 'பிப்ரவரி',
    'february': 'பிப்ரவரி',
    'mar': 'மார்ச்',
    'march': 'மார்ச்',
    'apr': 'ஏப்ரல்',
    'april': 'ஏப்ரல்',
    'may': 'மே',
    'jun': 'ஜூன்',
    'june': 'ஜூன்',
    'jul': 'ஜூலை',
    'july': 'ஜூலை',
    'aug': 'ஆகஸ்ட்',
    'august': 'ஆகஸ்ட்',
    'sep': 'செப்டம்பர்',
    'sept': 'செப்டம்பர்',
    'september': 'செப்டம்பர்',
    'oct': 'அக்டோபர்',
    'october': 'அக்டோபர்',
    'nov': 'நவம்பர்',
    'november': 'நவம்பர்',
    'dec': 'டிசம்பர்',
    'december': 'டிசம்பர்',
  };

  static const Map<String, String> _suffixMap = {
    'kku': 'க்கு',
    'ku': 'க்கு',
    'la': 'ல',
    'le': 'ல',
    'um': 'உம்',
  };

  /// Converts an integer in [0, 99999] into spoken Tamil words.
  static String integerToTamil(int n) {
    if (n < 0) return 'மைனஸ் ${integerToTamil(-n)}';
    if (n < 20) return _units[n];
    if (n < 100) {
      final t = n ~/ 10;
      final u = n % 10;
      return u == 0 ? _tens[t] : '${_tensPrefix[t]} ${_units[u]}';
    }
    if (n < 1000) {
      final h = n ~/ 100;
      final rem = n % 100;
      return rem == 0
          ? _hundreds[h]
          : '${_hundredsPrefix[h]} ${integerToTamil(rem)}';
    }
    if (n < 100000) {
      final th = n ~/ 1000;
      final rem = n % 1000;
      final thText = th == 1
          ? (rem == 0 ? 'ஆயிரம்' : 'ஆயிரத்து')
          : '${integerToTamil(th)} ${rem == 0 ? 'ஆயிரம்' : 'ஆயிரத்து'}';
      return rem == 0 ? thText : '$thText ${integerToTamil(rem)}';
    }
    // Larger integers: read digit by digit to remain natural and unambiguous.
    return digitsToTamil(n.toString());
  }

  /// Reads each digit `0-9` individually (ideal for phone numbers, OTPs, IDs).
  static String digitsToTamil(String digits) {
    final out = <String>[];
    for (var i = 0; i < digits.length; i++) {
      final code = digits.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        out.add(_units[code - 48]);
      }
    }
    return out.join(' ');
  }

  /// Normalizes times, dates, currency, percentages, measurements, phone
  /// numbers, and unambiguous standalone integers into spoken Tamil.
  static String normalize(String input) {
    if (input.trim().isEmpty) return input;
    var text = input;

    // 1. Phone numbers: optional +91 / +country followed by 8–12 digits/spaces/hyphens.
    text = text.replaceAllMapped(
      RegExp(r'(?<!\w)(?:\+91[\s-]?)?([6-9]\d{4}[\s-]?\d{5}|\d{10})(?!\w)'),
      (m) {
        final full = m.group(0)!;
        final digits = full.replaceAll(RegExp(r'\D'), '');
        if (digits.length >= 10) {
          return digitsToTamil(digits);
        }
        return full;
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
        return '${_months[month]} ${integerToTamil(day)} ${integerToTamil(year)}';
      },
    );

    // 3. Dates: "15 Aug 2026" or "15 August"
    text = text.replaceAllMapped(
      RegExp(
        r'\b(\d{1,2})\s+(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t|tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)(?:\s+(\d{4}))?\b',
        caseSensitive: false,
      ),
      (m) {
        final day = int.tryParse(m.group(1)!);
        final monthWord = _monthNames[m.group(2)!.toLowerCase()];
        final year = m.group(3) != null ? int.tryParse(m.group(3)!) : null;
        if (day == null || monthWord == null || day < 1 || day > 31) {
          return m.group(0)!;
        }
        if (year != null) {
          return '$monthWord ${integerToTamil(day)} ${integerToTamil(year)}';
        }
        return '$monthWord ${integerToTamil(day)}';
      },
    );

    // 4. Time with optional AM/PM and optional Tanglish suffix:
    //    e.g. "6:30 AM", "7 PM", "6:30-ku", "6:30"
    text = text.replaceAllMapped(
      RegExp(
        r'\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?(?:[- ]?(kku|ku|la|le|um))?\b',
        caseSensitive: false,
      ),
      (m) {
        final hourRaw = int.tryParse(m.group(1)!);
        final minStr = m.group(2);
        final meridiemRaw = m.group(3)?.toLowerCase().replaceAll('.', '');
        final suffixRaw = m.group(4)?.toLowerCase();

        // Only treat as time if ':' OR AM/PM is present!
        if (minStr == null && meridiemRaw == null) {
          return m.group(0)!;
        }
        final minute = minStr != null ? int.tryParse(minStr) : 0;
        if (hourRaw == null ||
            minute == null ||
            hourRaw < 0 ||
            hourRaw > 23 ||
            minute < 0 ||
            minute > 59) {
          return m.group(0)!;
        }

        final periodPrefix = _tamilPeriodForTime(hourRaw, meridiemRaw);
        final displayHour = hourRaw == 0
            ? 12
            : (hourRaw > 12 ? hourRaw - 12 : hourRaw);
        final hourTamil = integerToTamil(displayHour);
        final timeCore = minute == 0
            ? '$hourTamil மணி'
            : '$hourTamil ${integerToTamil(minute)}';
        final withPeriod = periodPrefix.isEmpty
            ? timeCore
            : '$periodPrefix $timeCore';
        if (suffixRaw != null && _suffixMap.containsKey(suffixRaw)) {
          return '$withPeriod${_suffixMap[suffixRaw]!}';
        }
        return withPeriod;
      },
    );

    // 5. Currency: ₹500, Rs. 500, Rs 500, 500 rupees
    text = text.replaceAllMapped(
      RegExp(r'(?:₹|Rs\.?\s*)(\d+(?:,\d{3})*)(?!\d)', caseSensitive: false),
      (m) {
        final clean = m.group(1)!.replaceAll(',', '');
        final val = int.tryParse(clean);
        if (val == null) return m.group(0)!;
        return '${integerToTamil(val)} ரூபாய்';
      },
    );
    text = text.replaceAllMapped(
      RegExp(r'\b(\d+)\s*(?:rupees|rupee|inr)\b', caseSensitive: false),
      (m) {
        final val = int.tryParse(m.group(1)!);
        if (val == null) return m.group(0)!;
        return '${integerToTamil(val)} ரூபாய்';
      },
    );

    // 6. Percentages: "20%", "20 percent"
    text = text.replaceAllMapped(
      RegExp(r'\b(\d+)(?:\s*%|\s+percent\b)', caseSensitive: false),
      (m) {
        final val = int.tryParse(m.group(1)!);
        if (val == null) return m.group(0)!;
        return '${integerToTamil(val)} சதவீதம்';
      },
    );

    // 7. Measurements: km, kg, ml, l, cm, m, °C, C, min, mins, hr, hrs
    text = text.replaceAllMapped(
      RegExp(
        r'\b(\d+)\s*(km|kg|g|mg|ml|cm|°c|mins|min|hrs|hr)\b',
        caseSensitive: false,
      ),
      (m) {
        final val = int.tryParse(m.group(1)!);
        final unit = m.group(2)!.toLowerCase();
        if (val == null) return m.group(0)!;
        const unitMap = {
          'km': 'கிலோமீட்டர்',
          'kg': 'கிலோகிராம்',
          'g': 'கிராம்',
          'mg': 'மில்லிகிராம்',
          'ml': 'மில்லிலிட்டர்',
          'cm': 'சென்டிமீட்டர்',
          '°c': 'டிகிரி செல்சியஸ்',
          'min': 'நிமிஷம்',
          'mins': 'நிமிஷம்',
          'hr': 'மணி நேரம்',
          'hrs': 'மணி நேரம்',
        };
        final tamilUnit = unitMap[unit];
        if (tamilUnit == null) return m.group(0)!;
        return '${integerToTamil(val)} $tamilUnit';
      },
    );

    // 8. Standalone unambiguous integers (skip decimals like 2.0.1, hex 0x1F, P8.4).
    text = text.replaceAllMapped(
      RegExp(r'(?<![\w.])(\d{1,5})(?:[- ](kku|ku|la|le|um))?(?![\w.])'),
      (m) {
        final val = int.tryParse(m.group(1)!);
        final suffixRaw = m.group(2)?.toLowerCase();
        if (val == null) return m.group(0)!;
        final tamilNum = integerToTamil(val);
        if (suffixRaw != null && _suffixMap.containsKey(suffixRaw)) {
          return '$tamilNum${_suffixMap[suffixRaw]!}';
        }
        return tamilNum;
      },
    );

    return text;
  }

  static String _tamilPeriodForTime(int hourRaw, String? meridiem) {
    if (meridiem == 'am') {
      if (hourRaw == 12) return 'நள்ளிரவு';
      return 'காலை';
    }
    if (meridiem == 'pm') {
      if (hourRaw == 12 || hourRaw <= 3) return 'மதியம்';
      if (hourRaw <= 6) return 'மாலை';
      return 'இரவு';
    }
    return '';
  }
}

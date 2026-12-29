//! Turkish text folding shared by ledger designation, reconciliation matching,
//! and tenant slug generation.

/// Case- and diacritic-insensitive form of Turkish text for matching bank
/// narratives, which arrive upper-cased and often ASCII-only ("EKIM 2026",
/// "EYLUL 2026"): lower-cases and maps ı/i̇/ş/ğ/ü/ö/ç to their ASCII letters.
///
/// Lower-casing `İ` (U+0130) yields `i` followed by U+0307 COMBINING DOT ABOVE;
/// the combining dot is dropped so that `İ`, `I`, `ı`, and `i` all fold to `i`.
/// Decomposed (NFD) input such as `S` + U+0327 is folded the same way.
pub fn fold_turkish(text: &str) -> String {
    text.chars()
        .flat_map(char::to_lowercase)
        .filter(|c| !matches!(c, '\u{0307}' | '\u{0306}' | '\u{0308}' | '\u{0327}'))
        .map(|c| match c {
            'ı' => 'i',
            'ş' => 's',
            'ğ' => 'g',
            'ü' => 'u',
            'ö' => 'o',
            'ç' => 'c',
            other => other,
        })
        .collect()
}

/// Matches explicit block labels without treating an empty label as block A.
/// Unlike inventory `block_code`, registration must not infer an address.
pub fn registration_block_code(label: &str) -> String {
    let folded = fold_turkish(label);
    let label = folded.trim();
    label
        .strip_suffix(" blok")
        .or_else(|| label.strip_suffix("-blok"))
        .or_else(|| label.strip_prefix("blok "))
        .or_else(|| label.strip_prefix("blok-"))
        .unwrap_or(label)
        .trim()
        .to_owned()
}

/// A flat's share out of the site's total shares (`x/total`).
pub fn land_share_label(share: i32, site_total: i64) -> String {
    format!("{share}/{}", site_total.max(i64::from(share)))
}

/// The code a block is registered under: "a blok", "A-Blok" and "A" are all `A`;
/// an empty name is `A`.
pub fn block_code(name: &str) -> String {
    let code = name
        .to_uppercase()
        .replace("BLOK", "")
        .replace(['-', '_', ' '], "")
        .trim()
        .to_string();
    if code.is_empty() {
        "A".to_string()
    } else {
        code
    }
}

/// Returns the site's explicit city when non-blank, otherwise falls back to
/// the last comma-separated segment of `address` (or an empty string).
pub fn site_city_or_fallback(city: &str, address: &str) -> String {
    let trimmed = city.trim();
    if !trimmed.is_empty() {
        return trimmed.to_string();
    }
    if address.contains(',') {
        return address.rsplit(',').next().unwrap_or("").trim().to_string();
    }
    String::new()
}

/// Natural sort key for flat labels (`A Blok D:2` before `A Blok D:10`, block then flat number).
///
/// Digit runs that overflow `u64` fall back to `0` (not expected for real flat labels).
#[must_use]
pub fn flat_key(label: &str) -> Vec<(&str, u64)> {
    let mut key = Vec::new();
    let mut rest = label;
    while !rest.is_empty() {
        let start = rest
            .find(|c: char| c.is_ascii_digit())
            .unwrap_or(rest.len());
        let (text, tail) = rest.split_at(start);
        let end = tail
            .find(|c: char| !c.is_ascii_digit())
            .unwrap_or(tail.len());
        let (digits, next) = tail.split_at(end);
        key.push((text, digits.parse().unwrap_or(0)));
        rest = next;
    }
    key
}

#[cfg(test)]
mod tests {
    use super::{flat_key, fold_turkish, site_city_or_fallback};

    #[test]
    fn flat_key_orders_blocks_and_unit_numbers_naturally() {
        let mut labels = ["A Blok D:10", "B Blok D:1", "A Blok D:2", "A Blok D:1"];
        labels.sort_by(|a, b| flat_key(a).cmp(&flat_key(b)));
        assert_eq!(
            labels,
            ["A Blok D:1", "A Blok D:2", "A Blok D:10", "B Blok D:1"]
        );
    }

    #[test]
    fn folds_turkish_letters_in_both_cases() {
        let cases = [
            ("İSTANBUL", "istanbul"),
            ("ISPARTA", "isparta"),
            ("ılık", "ilik"),
            ("EKİM 2026", "ekim 2026"),
            ("ŞUBAT", "subat"),
            ("Ağustos", "agustos"),
            ("ÜSKÜDAR", "uskudar"),
            ("ÖĞRETMEN", "ogretmen"),
            ("ÇAĞLAYAN", "caglayan"),
            ("Yıldız Park Evleri", "yildiz park evleri"),
        ];
        for (input, expected) in cases {
            assert_eq!(fold_turkish(input), expected, "{input}");
        }
    }

    #[test]
    fn folds_decomposed_input_like_composed_input() {
        // "Şiş" written with combining cedilla (NFD) and "İ" as I + combining dot.
        assert_eq!(fold_turkish("S\u{0327}is\u{0327}"), "sis");
        assert_eq!(fold_turkish("I\u{0307}zmir"), "izmir");
        assert_eq!(fold_turkish("g\u{0306}u\u{0308}o\u{0308}c\u{0327}"), "guoc");
    }

    #[test]
    fn keeps_punctuation_and_whitespace() {
        assert_eq!(fold_turkish("  A-Blok / D:14 "), "  a-blok / d:14 ");
    }

    #[test]
    fn site_city_prefers_explicit_city_then_last_comma_segment() {
        assert_eq!(
            site_city_or_fallback("  Ankara ", "Kadıköy, İstanbul"),
            "Ankara"
        );
        assert_eq!(site_city_or_fallback("   ", "Çankaya, Ankara "), "Ankara");
        assert_eq!(site_city_or_fallback("", "Atatürk Cad. No:5"), "");
        assert_eq!(site_city_or_fallback("", ""), "");
    }
}

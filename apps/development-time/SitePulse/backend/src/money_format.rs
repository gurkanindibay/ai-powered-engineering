//! Turkish money formatting shared by the persistence and service layers.

use rust_decimal::Decimal;
use sitepulse_domain::domain::round_money;

/// `1234.5` -> `1.234,50` (Turkish grouping, always two decimals).
pub fn format_try(amount: Decimal) -> String {
    let rounded = round_money(amount);
    let negative = rounded.is_sign_negative() && !rounded.is_zero();
    let text = format!("{:.2}", rounded.abs());
    let (int_part, frac) = text.split_once('.').unwrap_or((&text, "00"));
    let mut grouped = String::new();
    for (i, ch) in int_part.chars().enumerate() {
        if i > 0 && (int_part.len() - i) % 3 == 0 {
            grouped.push('.');
        }
        grouped.push(ch);
    }
    format!("{}{},{}", if negative { "-" } else { "" }, grouped, frac)
}

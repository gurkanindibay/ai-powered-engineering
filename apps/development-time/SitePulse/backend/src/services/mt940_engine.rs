use chrono::NaiveDate;
use regex::Regex;
use rust_decimal::Decimal;
use std::collections::HashMap;
use std::str::FromStr;

use crate::models::{BankTransactionItem, SkippedStatementEntry};
use std::sync::LazyLock;

/// Compiled once; `all_patterns_compile` guarantees it is `Ok`.
static MT940_TAG_RE: LazyLock<Result<Regex, regex::Error>> =
    LazyLock::new(|| Regex::new(r"^:([0-9]{2}[A-Z]?):(.*)$"));
/// Compiled once; `all_patterns_compile` guarantees it is `Ok`.
static MT940_TAG_61_RE: LazyLock<Result<Regex, regex::Error>> = LazyLock::new(|| {
    Regex::new(
        r"^(\d{6})(?:\d{4})?([CD]|RC|RD|CR|DR)([0-9]+,[0-9]{2})([A-Z0-9]{4})?(?:([^/\n]+))?(?://([^\n]+))?",
    )
});

/// Errors produced while parsing MT940 or delimited bank statements.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum StatementParseError {
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    Internal(String),
}

/// Ids for lines that carry no bank reference. They are derived from the line's
/// content (not its position), so the same line keeps its id when uploaded again
/// and another payment gets another one. Same scheme as the Flutter parser.
#[derive(Default)]
pub(crate) struct FallbackIds(HashMap<String, usize>);

impl FallbackIds {
    pub(crate) fn next(&mut self, date: NaiveDate, amount: Decimal, text: &str) -> String {
        let seed = format!("{date}|{}|{text}", amount.normalize());
        let (mut h1, mut h2) = (0x811c_9dc5_u32, 0x9e37_79b9_u32);
        for byte in seed.bytes() {
            h1 = (h1 ^ u32::from(byte)).wrapping_mul(0x0100_0193);
            h2 = (h2 ^ u32::from(byte.wrapping_add(0x5a))).wrapping_mul(0x85eb_ca6b);
        }
        let base = format!("AUTO-{h1:08x}{h2:08x}");
        let count = self.0.entry(base.clone()).or_insert(0);
        *count += 1;
        if *count == 1 {
            base
        } else {
            format!("{base}-{count}")
        }
    }
}

pub struct Mt940Engine;

impl Default for Mt940Engine {
    fn default() -> Self {
        Self::new()
    }
}

impl Mt940Engine {
    pub fn new() -> Self {
        Self
    }

    /// Parses a standard SWIFT MT940 statement string into structured BankTransactionItem records.
    /// Only incoming credits are returned; see [`Mt940Engine::parse_report`].
    pub fn parse(&self, content: &str) -> Result<Vec<BankTransactionItem>, StatementParseError> {
        self.parse_report(content)
            .map(|(transactions, _)| transactions)
    }

    /// Parses an MT940 statement and also reports every `:61:` entry that was
    /// not imported. Debits (`D`/`DR`) and reversals (`RC`/`RD`) are skipped:
    /// they are not incoming resident payments, and importing them as positive
    /// amounts would let an outgoing transfer settle a resident's dues.
    pub fn parse_report(
        &self,
        content: &str,
    ) -> Result<(Vec<BankTransactionItem>, Vec<SkippedStatementEntry>), StatementParseError> {
        let mut transactions: Vec<BankTransactionItem> = Vec::new();
        let mut skipped: Vec<SkippedStatementEntry> = Vec::new();
        let lines: Vec<&str> = content.lines().collect();

        let mut current_tag: Option<String> = None;
        let mut current_61: Option<(usize, String)> = None;
        let mut current_86: Vec<String> = Vec::new();

        // Tag pattern: :TAG:
        let tag_regex = MT940_TAG_RE
            .as_ref()
            .map_err(|e| StatementParseError::Internal(e.to_string()))?;

        let mut fallback_ids = FallbackIds::default();
        let mut finalize_transaction =
            |t_61: &str, t_86: &[String]| -> Result<BankTransactionItem, StatementParseError> {
                let parsed_61 = Self::parse_tag_61(t_61).ok_or_else(|| {
                    StatementParseError::Invalid(
                        "Unrecognized :61: statement line (date, mark or amount missing)."
                            .to_string(),
                    )
                })?;
                match parsed_61.mark.as_str() {
                    "C" | "CR" => {}
                    "RD" | "RC" => {
                        return Err(StatementParseError::Invalid(format!(
                            "Reversal entry ({}) is not an incoming payment.",
                            parsed_61.mark
                        )))
                    }
                    other => {
                        return Err(StatementParseError::Invalid(format!(
                            "Debit entry ({}) is not an incoming payment.",
                            other
                        )))
                    }
                }
                let narrative = if !t_86.is_empty() {
                    t_86.join(" ").trim().to_string()
                } else {
                    parsed_61
                        .reference
                        .clone()
                        .unwrap_or_else(|| "MT940 Transaction".to_string())
                };

                // `NTRFNONREF` without `//` is the customer field, not a bank reference.
                let bank_reference = parsed_61.reference.clone().filter(|_| t_61.contains("//"));
                let transaction_id = bank_reference.unwrap_or_else(|| {
                    fallback_ids.next(parsed_61.date, parsed_61.amount, &narrative)
                });
                Ok(BankTransactionItem {
                    transaction_id,
                    date: parsed_61.date,
                    amount: parsed_61.amount,
                    currency: "TRY".to_string(),
                    description: narrative,
                    sender_name: None,
                    sender_iban: None,
                    reference_no: parsed_61.reference,
                })
            };

        let mut record = |entry: (usize, String),
                          t_86: &[String],
                          out: &mut Vec<BankTransactionItem>,
                          skipped: &mut Vec<SkippedStatementEntry>| {
            match finalize_transaction(&entry.1, t_86) {
                Ok(item) => out.push(item),
                Err(reason) => skipped.push(SkippedStatementEntry {
                    line_number: entry.0,
                    reason: reason.to_string(),
                    content: format!(":61:{}", entry.1),
                }),
            }
        };

        for (line_idx, raw_line) in lines.iter().enumerate() {
            let line = raw_line.trim_end();
            if line.is_empty() || line == "-" {
                continue;
            }

            if let Some(caps) = tag_regex.captures(line) {
                let tag = caps.get(1).map_or("", |m| m.as_str()).to_string();
                let rest = caps.get(2).map_or("", |m| m.as_str()).to_string();

                if tag == "61" {
                    // If we already had a transaction in flight, finalize it
                    if let Some(prev_61) = current_61.take() {
                        record(prev_61, &current_86, &mut transactions, &mut skipped);
                        current_86.clear();
                    }
                    current_61 = Some((line_idx + 1, rest));
                    current_tag = Some("61".to_string());
                } else if tag == "86" {
                    current_86.push(rest);
                    current_tag = Some("86".to_string());
                } else {
                    // Another tag (like :62F: or :20:)
                    if let Some(prev_61) = current_61.take() {
                        record(prev_61, &current_86, &mut transactions, &mut skipped);
                        current_86.clear();
                    }
                    current_tag = Some(tag);
                }
            } else {
                // Continuation line of multi-line field
                if current_tag.as_deref() == Some("86") {
                    current_86.push(line.to_string());
                }
            }
        }

        // Finalize last transaction if exists
        if let Some(last_61) = current_61.take() {
            record(last_61, &current_86, &mut transactions, &mut skipped);
        }

        Ok((transactions, skipped))
    }

    /// Parses a SWIFT MT940 tag :61: statement line.
    /// Standard format: YYMMDD[MMDD]D/C[R]AmountNTypeReference[//BankReference]
    /// Example: "2609150915CR1423,33NTRFNONREF//TXN77889" or "260915CR1423,33NTRF"
    fn parse_tag_61(raw: &str) -> Option<Tag61Parsed> {
        let regex = MT940_TAG_61_RE.as_ref().ok()?;

        let caps = regex.captures(raw.trim())?;

        let date_str = caps.get(1)?.as_str(); // YYMMDD
        let mark = caps.get(2)?.as_str().to_string(); // C, D, RC, RD (CR/DR tolerated)
        let amount_str = caps.get(3)?.as_str(); // 1423,33
        let bank_ref = caps
            .get(6)
            .or_else(|| caps.get(5))
            .map(|m| m.as_str().trim().to_string());

        let year: i32 = 2000 + date_str[0..2].parse::<i32>().ok()?;
        let month: u32 = date_str[2..4].parse::<u32>().ok()?;
        let day: u32 = date_str[4..6].parse::<u32>().ok()?;
        let date = NaiveDate::from_ymd_opt(year, month, day)?;

        let decimal_str = amount_str.replace(',', ".");
        let amount = Decimal::from_str(&decimal_str).ok()?;

        Some(Tag61Parsed {
            date,
            mark,
            amount,
            reference: bank_ref,
        })
    }
}

struct Tag61Parsed {
    date: NaiveDate,
    /// Debit/credit mark: `C` credit, `D` debit, `RC`/`RD` reversals.
    mark: String,
    amount: Decimal,
    reference: Option<String>,
}

#[cfg(test)]
mod pattern_tests {
    use super::*;

    #[test]
    fn all_patterns_compile() {
        for (name, pattern) in [
            ("MT940_TAG_RE", &*MT940_TAG_RE),
            ("MT940_TAG_61_RE", &*MT940_TAG_61_RE),
        ] {
            assert!(
                pattern.is_ok(),
                "{name} failed to compile: {:?}",
                pattern.as_ref().err()
            );
        }
    }
}

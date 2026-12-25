use chrono::NaiveDate;
use regex::Regex;
use rust_decimal::Decimal;
use std::str::FromStr;

use crate::models::{BankStatementFormat, BankTransactionItem, SkippedStatementEntry};
use crate::services::mt940_engine::{FallbackIds, Mt940Engine, StatementParseError};
use std::sync::LazyLock;

/// Compiled once; `all_patterns_compile` guarantees it is `Ok`.
static DATE_IN_TEXT_RE: LazyLock<Result<Regex, regex::Error>> =
    LazyLock::new(|| Regex::new(r"\b(\d{2}[./]\d{2}[./]\d{4}|\d{4}-\d{2}-\d{2})\b"));
/// Compiled once; `all_patterns_compile` guarantees it is `Ok`.
static AMOUNT_IN_TEXT_RE: LazyLock<Result<Regex, regex::Error>> = LazyLock::new(|| {
    Regex::new(r"₺?\s*([0-9]{1,3}(?:\.[0-9]{3})*,[0-9]{2}|[0-9]+[.,][0-9]{2})\s*(?:TL|TRY)?")
});

const BAD_AMOUNT: &str = "No transaction amount could be recognized on this line.";
const BAD_DATE: &str = "The date is unreadable or does not exist in the calendar.";

/// Columns named by a CSV header row.
struct Columns {
    delimiter: char,
    date: Option<usize>,
    amount: usize,
}

/// Result of parsing a statement: imported transactions plus every entry that
/// was skipped and why.
#[derive(Debug, Clone, Default)]
pub struct ParseReport {
    pub transactions: Vec<BankTransactionItem>,
    pub skipped: Vec<SkippedStatementEntry>,
}

pub struct BankStatementParser {
    mt940_engine: Mt940Engine,
}

impl Default for BankStatementParser {
    fn default() -> Self {
        Self::new()
    }
}

impl BankStatementParser {
    pub fn new() -> Self {
        Self {
            mt940_engine: Mt940Engine::new(),
        }
    }

    /// Automatically detects statement format or respects specified format, parsing rows into transactions.
    /// Rows without a date are dated today in the default site time zone; use [`Self::parse_statement_report`]
    /// to choose the fallback date and to see which rows were skipped.
    pub fn parse_statement(
        &self,
        content: &str,
        format_opt: Option<BankStatementFormat>,
    ) -> Result<Vec<BankTransactionItem>, StatementParseError> {
        self.parse_statement_report(
            content,
            format_opt,
            crate::domain::clock::local_date(
                &crate::models::default_site_timezone(),
                crate::e2e_clock::now_utc(),
            ),
        )
        .map(|report| report.transactions)
    }

    /// Parses a statement and reports every entry that was not imported.
    ///
    /// `fallback_date` is used for rows that carry no recognizable date, so the
    /// result is deterministic for a given input and import context.
    ///
    /// Limits: `Excel` content is read as delimited text (binary `.xlsx` is not
    /// decoded), a quoted CSV field may not span lines, and currency is assumed
    /// to be TRY.
    pub fn parse_statement_report(
        &self,
        content: &str,
        format_opt: Option<BankStatementFormat>,
        fallback_date: NaiveDate,
    ) -> Result<ParseReport, StatementParseError> {
        let trimmed = content.trim();
        if trimmed.is_empty() {
            return Ok(ParseReport::default());
        }

        let format = format_opt.unwrap_or(BankStatementFormat::Auto);
        let is_mt940 = match format {
            BankStatementFormat::Mt940 => true,
            BankStatementFormat::Excel | BankStatementFormat::Csv => false,
            BankStatementFormat::Auto => {
                trimmed.starts_with(":20:")
                    || (trimmed.contains(":61:") && trimmed.contains(":86:"))
            }
        };

        if is_mt940 {
            let (transactions, skipped) = self.mt940_engine.parse_report(trimmed)?;
            Ok(ParseReport {
                transactions,
                skipped,
            })
        } else {
            Ok(self.parse_tabular_or_lines(trimmed, fallback_date))
        }
    }

    /// Parses tabular text, CSV, TSV, or single/multi-line Turkish bank transaction statements.
    fn parse_tabular_or_lines(&self, content: &str, fallback_date: NaiveDate) -> ParseReport {
        let mut report = ParseReport::default();
        let mut columns: Option<Columns> = None;
        let mut ids = FallbackIds::default();

        for (idx, raw_line) in content.lines().enumerate() {
            let line = raw_line.trim_start_matches('\u{feff}').trim();
            if line.is_empty() {
                continue;
            }
            // Common table headers name the columns.
            let lower = line.to_lowercase();
            if (lower.contains("tarih") || lower.contains("date"))
                && (lower.contains("tutar") || lower.contains("amount") || lower.contains("alacak"))
                && !Self::has_amount_field(line)
            {
                columns = Self::header_columns(line);
                continue;
            }

            let parsed = match columns {
                // A row too short to reach the amount column is read by content.
                Some(ref named)
                    if Self::split_delimited(line, named.delimiter).len() > named.amount =>
                {
                    self.parse_named_columns(line, named, fallback_date)
                }
                _ => self.parse_single_line(line, idx + 1, fallback_date),
            };
            match parsed {
                Ok(mut item) => {
                    if item.transaction_id.is_empty() {
                        item.transaction_id = ids.next(item.date, item.amount, &item.description);
                    }
                    report.transactions.push(item);
                }
                Err(reason) => report.skipped.push(SkippedStatementEntry {
                    line_number: idx + 1,
                    reason: reason.to_string(),
                    content: line.to_string(),
                }),
            }
        }

        report
    }

    fn delimiter_of(line: &str) -> Option<char> {
        // Delimiters inside quoted fields do not count.
        let outside: String = line.split('"').step_by(2).collect();
        ['\t', ';', '|']
            .into_iter()
            .find(|d| outside.contains(*d))
            // Only if multiple commas and not just decimal comma
            .or_else(|| (outside.matches(',').count() >= 2).then_some(','))
    }

    /// Splits a CSV/TSV line; a quoted field may hold the delimiter and `""`.
    fn split_delimited(line: &str, delimiter: char) -> Vec<String> {
        let mut fields = Vec::new();
        let mut field = String::new();
        let mut quoted = false;
        let mut chars = line.chars().peekable();
        while let Some(c) = chars.next() {
            if quoted {
                if c != '"' {
                    field.push(c);
                } else if chars.next_if_eq(&'"').is_some() {
                    field.push('"');
                } else {
                    quoted = false;
                }
            } else if c == '"' && field.trim().is_empty() {
                quoted = true;
            } else if c == delimiter {
                fields.push(field.trim().to_string());
                field.clear();
            } else {
                field.push(c);
            }
        }
        fields.push(field.trim().to_string());
        fields
    }

    /// True for a data row: header cells are names, never amounts.
    fn has_amount_field(line: &str) -> bool {
        Self::delimiter_of(line).is_some_and(|delimiter| {
            Self::split_delimited(line, delimiter)
                .iter()
                .any(|field| Self::extract_amount(field).is_some())
        })
    }

    fn header_columns(line: &str) -> Option<Columns> {
        let delimiter = Self::delimiter_of(line)?;
        let names: Vec<String> = Self::split_delimited(line, delimiter)
            .iter()
            .map(|name| name.to_lowercase())
            .collect();
        let find = |keys: &[&str]| {
            names
                .iter()
                .position(|n| keys.iter().any(|k| n.contains(k)))
        };
        Some(Columns {
            delimiter,
            date: find(&["tarih", "date", "valor"]),
            amount: find(&["tutar", "amount", "alacak", "miktar", "credit"])?,
        })
    }

    /// Reads the amount and date from the header's columns only.
    fn parse_named_columns(
        &self,
        line: &str,
        columns: &Columns,
        fallback_date: NaiveDate,
    ) -> Result<BankTransactionItem, &'static str> {
        let parts = Self::split_delimited(line, columns.delimiter);
        let amount = parts
            .get(columns.amount)
            .and_then(|field| Self::extract_amount(field))
            .filter(|amount| !amount.is_zero())
            .ok_or(BAD_AMOUNT)?;
        let date = match columns.date {
            Some(at) => parts
                .get(at)
                .and_then(|field| field.split([' ', 'T']).next())
                .and_then(Self::extract_date)
                .ok_or(BAD_DATE)?,
            None => fallback_date,
        };
        let rest: Vec<&str> = parts
            .iter()
            .enumerate()
            .filter(|(i, _)| *i != columns.amount && Some(*i) != columns.date)
            .map(|(_, part)| part.as_str())
            .collect();
        let reference = rest.iter().find(|p| Self::is_reference(p));
        let description = rest
            .iter()
            .filter(|p| p.len() > 3 && !Self::is_reference(p))
            .copied()
            .collect::<Vec<_>>()
            .join(" ");
        Ok(BankTransactionItem {
            transaction_id: reference.map_or_else(String::new, |r| r.to_string()),
            date,
            amount,
            currency: "TRY".to_string(),
            description: if description.is_empty() {
                line.to_string()
            } else {
                description
            },
            sender_name: None,
            sender_iban: None,
            reference_no: None,
        })
    }

    fn is_reference(part: &str) -> bool {
        part.starts_with("TXN-") || part.starts_with("DEC-") || part.starts_with("REF-")
    }

    /// Parses a single line representing a transaction.
    /// Handles delimiter separation (; , \t |) or unstructured Turkish bank transfer text like:
    /// "HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33"
    fn parse_single_line(
        &self,
        line: &str,
        row_num: usize,
        fallback_date: NaiveDate,
    ) -> Result<BankTransactionItem, &'static str> {
        let impossible_date = DATE_IN_TEXT_RE.as_ref().is_ok_and(|re| {
            re.find_iter(line)
                .any(|m| Self::extract_date(m.as_str()).is_none())
        });
        if impossible_date {
            return Err(BAD_DATE);
        }

        if let Some(delimiter) = Self::delimiter_of(line) {
            let parts = Self::split_delimited(line, delimiter);
            let parts: Vec<&str> = parts.iter().map(String::as_str).collect();
            if parts.len() >= 2 {
                return self
                    .parse_delimited_parts(&parts, row_num, fallback_date)
                    .ok_or(BAD_AMOUNT);
            }
        }

        // Unstructured free-form line parsing (e.g. "HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33")
        self.parse_freeform_line(line, fallback_date)
            .ok_or(BAD_AMOUNT)
    }

    fn parse_delimited_parts(
        &self,
        parts: &[&str],
        row_num: usize,
        fallback_date: NaiveDate,
    ) -> Option<BankTransactionItem> {
        let mut detected_date: Option<NaiveDate> = None;
        let mut detected_amount: Option<Decimal> = None;
        let mut detected_desc: Option<String> = None;
        let mut detected_ref: Option<String> = None;

        for part in parts {
            if detected_date.is_none() {
                if let Some(d) = Self::extract_date(part) {
                    detected_date = Some(d);
                    continue;
                }
            }

            if detected_amount.is_none() {
                if let Some(a) = Self::extract_amount(part) {
                    detected_amount = Some(a);
                    continue;
                }
            }

            if Self::is_reference(part) {
                detected_ref = Some(part.to_string());
                continue;
            }

            if part.len() > 3 {
                if let Some(ref existing) = detected_desc {
                    detected_desc = Some(format!("{} {}", existing, part));
                } else {
                    detected_desc = Some(part.to_string());
                }
            }
        }

        let amount = detected_amount?;
        let date = detected_date.unwrap_or(fallback_date);
        let description =
            detected_desc.unwrap_or_else(|| format!("Banka İşlemi Satır {}", row_num));
        // Empty: the caller derives an id from the line's content.
        let txn_id = detected_ref.unwrap_or_default();

        Some(BankTransactionItem {
            transaction_id: txn_id,
            date,
            amount,
            currency: "TRY".to_string(),
            description,
            sender_name: None,
            sender_iban: None,
            reference_no: None,
        })
    }

    fn parse_freeform_line(
        &self,
        line: &str,
        fallback_date: NaiveDate,
    ) -> Option<BankTransactionItem> {
        // Dates are removed first so they are never read as money.
        let without_dates = DATE_IN_TEXT_RE.as_ref().ok()?.replace_all(line, " ");
        let amount = Self::extract_amount_from_text(&without_dates).filter(|a| !a.is_zero())?;
        let date = Self::extract_date_from_text(line).unwrap_or(fallback_date);

        // Clean amount and currency tokens from description
        let description = line.to_string();

        Some(BankTransactionItem {
            transaction_id: String::new(),
            date,
            amount,
            currency: "TRY".to_string(),
            description: description.trim().to_string(),
            sender_name: None,
            sender_iban: None,
            reference_no: None,
        })
    }

    /// Extracts date from a single token (e.g. "15.09.2026", "2026-09-15", "15/09/2026").
    pub fn extract_date(token: &str) -> Option<NaiveDate> {
        let clean = token.trim();
        // dd.mm.yyyy
        if let Ok(d) = NaiveDate::parse_from_str(clean, "%d.%m.%Y") {
            return Some(d);
        }
        // yyyy-mm-dd
        if let Ok(d) = NaiveDate::parse_from_str(clean, "%Y-%m-%d") {
            return Some(d);
        }
        // dd/mm/yyyy
        if let Ok(d) = NaiveDate::parse_from_str(clean, "%d/%m/%Y") {
            return Some(d);
        }
        None
    }

    /// Searches text for date pattern.
    pub fn extract_date_from_text(text: &str) -> Option<NaiveDate> {
        let re = DATE_IN_TEXT_RE.as_ref().ok()?;
        if let Some(m) = re.find(text) {
            return Self::extract_date(m.as_str());
        }
        None
    }

    /// Extracts decimal amount from a single token (e.g. "₺1.423,33", "1.423,33", "1423.33").
    pub fn extract_amount(token: &str) -> Option<Decimal> {
        let mut cleaned = token
            .replace('₺', "")
            .replace("TL", "")
            .replace("TRY", "")
            .replace(['$', '€'], "")
            .trim()
            .to_string();

        if cleaned.is_empty() {
            return None;
        }

        // Turkish format: "1.423,33" -> dot is thousand separator, comma is decimal
        if cleaned.contains('.') && cleaned.contains(',') {
            cleaned = cleaned.replace('.', "").replace(',', ".");
        } else if cleaned.contains(',') {
            // "1423,33" -> replace comma with dot
            cleaned = cleaned.replace(',', ".");
        }

        Decimal::from_str(&cleaned).ok()
    }

    /// Searches text for currency amounts like "₺1.423,33", "1.423,33 TL", "1423.33".
    pub fn extract_amount_from_text(text: &str) -> Option<Decimal> {
        // Pattern: Optional ₺, digits, optional dots/commas, 2 decimal digits, optional TL/TRY
        let re = AMOUNT_IN_TEXT_RE.as_ref().ok()?;
        if let Some(caps) = re.captures(text) {
            if let Some(m) = caps.get(1) {
                return Self::extract_amount(m.as_str());
            }
        }
        None
    }
}

#[cfg(test)]
mod pattern_tests {
    use super::*;

    #[test]
    fn all_patterns_compile() {
        for (name, pattern) in [
            ("DATE_IN_TEXT_RE", &*DATE_IN_TEXT_RE),
            ("AMOUNT_IN_TEXT_RE", &*AMOUNT_IN_TEXT_RE),
        ] {
            assert!(
                pattern.is_ok(),
                "{name} failed to compile: {:?}",
                pattern.as_ref().err()
            );
        }
    }
}

#[cfg(test)]
mod import_batch_tests {
    use super::*;

    type TestResult = Result<(), Box<dyn std::error::Error>>;

    fn report(content: &str) -> Result<ParseReport, StatementParseError> {
        BankStatementParser::new().parse_statement_report(content, None, NaiveDate::default())
    }

    #[test]
    fn mt940_lines_without_bank_reference_get_content_ids() -> TestResult {
        let id = |date: &str, name: &str| -> Result<String, Box<dyn std::error::Error>> {
            let content = format!(":20:S\n:61:{date}C1500,00NTRFNONREF\n:86:{name}\n-");
            let parsed = report(&content)?;
            Ok(parsed
                .transactions
                .first()
                .ok_or("no transaction")?
                .transaction_id
                .clone())
        };
        assert_ne!(id("261018", "Ayse")?, id("261118", "Gul")?);
        assert_eq!(id("261118", "Gul")?, id("261118", "Gul")?);
        Ok(())
    }

    // The Flutter parser asserts the same id for the same line.
    #[test]
    fn content_id_matches_the_flutter_parser() -> TestResult {
        let parsed = report(":20:S\n:61:261118C1500,00NTRFNONREF\n:86:Gul aidat\n-")?;
        let first = parsed.transactions.first().ok_or("no transaction")?;
        assert_eq!(first.transaction_id, "AUTO-439484f3dda72ab5");
        Ok(())
    }

    #[test]
    fn data_row_naming_the_columns_keeps_the_column_mapping() -> TestResult {
        let parsed = report(
            "Tarih;Referans;Açıklama;Tutar\n\
             18.11.2026;REF-1;tarih ve tutar düzeltme;10,00\n\
             18.11.2026;REF-2;b;20,00\n",
        )?;
        let ids: Vec<&str> = parsed
            .transactions
            .iter()
            .map(|t| t.transaction_id.as_str())
            .collect();
        assert_eq!(ids, ["REF-1", "REF-2"]);
        Ok(())
    }

    #[test]
    fn quoted_csv_reads_named_columns_and_lists_bad_lines() -> TestResult {
        let parsed = report(
            "\"Tarih\",\"Referans\",\"Açıklama\",\"Tutar\"\n\
             \"18.11.2026\",\"REF-1\",\"Ayşe Kaya, A Blok Daire 1\",\"1.500,00\"\n\
             \"18.11.2026\",\"REF-2\",\"x\",\"bin\"\n\
             \"31.02.2027\",\"REF-3\",\"x\",\"10,00\"\n",
        )?;
        let amounts: Vec<String> = parsed
            .transactions
            .iter()
            .map(|t| t.amount.to_string())
            .collect();
        assert_eq!(amounts, ["1500.00"]);
        let lines: Vec<usize> = parsed.skipped.iter().map(|s| s.line_number).collect();
        assert_eq!(lines, [3, 4]);
        Ok(())
    }
}

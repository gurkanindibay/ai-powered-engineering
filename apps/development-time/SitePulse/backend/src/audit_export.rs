//! Rendering of the protected audit export: sensitive-column masking and CSV.
//!
//! `source_ip`, `user_agent` and `session_reference` identify devices and
//! sessions of the people in the audit trail, so they are removed from every
//! exported row unless the caller explicitly asks for them and is permitted.
//! CSV output follows RFC 4180 quoting and neutralises spreadsheet formulas.
use serde_json::Value;

/// Default number of rows in one export.
pub const DEFAULT_EXPORT_ROWS: i64 = 1000;
/// Hard upper bound of rows in one export.
pub const MAX_EXPORT_ROWS: i64 = 5000;

/// Columns removed from exported rows unless explicitly included.
pub const SENSITIVE_COLUMNS: [&str; 3] = ["source_ip", "user_agent", "session_reference"];

/// Fixed CSV column order (every `audit_events` column, `changes` last).
pub const CSV_COLUMNS: [&str; 19] = [
    "event_id",
    "schema_version",
    "occurred_at",
    "request_id",
    "actor_kind",
    "actor_id",
    "actor_role",
    "source_ip",
    "user_agent",
    "session_reference",
    "support_grant_id",
    "site_id",
    "unit_id",
    "action",
    "resource_type",
    "resource_id",
    "outcome",
    "policy_version",
    "changes",
];

/// Export format requested by the caller.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportFormat {
    Json,
    Csv,
}

impl ExportFormat {
    /// Parse the `format` query value; absent means JSON.
    #[must_use]
    pub fn parse(value: Option<&str>) -> Option<Self> {
        match value.map(str::trim) {
            None | Some("" | "json") => Some(Self::Json),
            Some("csv") => Some(Self::Csv),
            Some(_) => None,
        }
    }

    /// File extension used in the download name.
    #[must_use]
    pub const fn extension(self) -> &'static str {
        match self {
            Self::Json => "json",
            Self::Csv => "csv",
        }
    }
}

/// Remove the sensitive columns from every row unless `include_sensitive`.
pub fn mask_events(events: &mut [Value], include_sensitive: bool) {
    if include_sensitive {
        return;
    }
    for event in events {
        if let Some(object) = event.as_object_mut() {
            for column in SENSITIVE_COLUMNS {
                object.remove(column);
            }
        }
    }
}

fn is_masked(column: &str, include_sensitive: bool) -> bool {
    !include_sensitive && SENSITIVE_COLUMNS.contains(&column)
}

/// Prefix cells a spreadsheet would execute as a formula.
fn neutralise_formula(text: &str) -> String {
    match text
        .trim_start()
        .chars()
        .next()
        .or_else(|| text.chars().next())
    {
        Some(
            '=' | '+' | '-' | '@' | '\t' | '\r' | '\u{ff1d}' | '\u{ff0b}' | '\u{ff0d}' | '\u{ff20}',
        ) => format!("'{text}"),
        _ => text.to_string(),
    }
}

fn cell(value: Option<&Value>) -> String {
    match value {
        None | Some(Value::Null) => String::new(),
        Some(Value::String(text)) => neutralise_formula(text),
        Some(other) => other.to_string(),
    }
}

fn escape(field: &str) -> String {
    if field.contains([',', '"', '\n', '\r']) {
        format!("\"{}\"", field.replace('"', "\"\""))
    } else {
        field.to_string()
    }
}

/// Render rows as CSV with a header; masked columns are left out entirely.
#[must_use]
pub fn to_csv(events: &[Value], include_sensitive: bool) -> String {
    let columns: Vec<&str> = CSV_COLUMNS
        .iter()
        .copied()
        .filter(|c| !is_masked(c, include_sensitive))
        .collect();
    let mut out = columns.join(",");
    out.push_str("\r\n");
    for event in events {
        let row: Vec<String> = columns
            .iter()
            .map(|column| escape(&cell(event.get(*column))))
            .collect();
        out.push_str(&row.join(","));
        out.push_str("\r\n");
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn event() -> Value {
        json!({
            "event_id": 7,
            "occurred_at": "2026-01-01T00:00:00Z",
            "request_id": "r1",
            "actor_kind": "USER",
            "actor_id": "a,b",
            "source_ip": "10.0.0.1/32",
            "user_agent": "Agent \"X\"",
            "session_reference": "sess-1",
            "action": "PAYMENT_RECORDED",
            "resource_type": "payments",
            "resource_id": "=HYPERLINK(\"x\")",
            "outcome": "SUCCESS",
            "changes": {"note": "line1\nline2"}
        })
    }

    #[test]
    fn masking_removes_sensitive_columns_by_default() {
        let mut rows = vec![event()];
        mask_events(&mut rows, false);
        for column in SENSITIVE_COLUMNS {
            assert!(rows[0].get(column).is_none(), "{column} must be removed");
        }
        assert_eq!(rows[0]["request_id"], "r1");
    }

    #[test]
    fn masking_keeps_columns_when_explicitly_included() {
        let mut rows = vec![event()];
        mask_events(&mut rows, true);
        assert_eq!(rows[0]["source_ip"], "10.0.0.1/32");
    }

    #[test]
    fn csv_omits_masked_columns_and_escapes_fields() {
        let csv = to_csv(&[event()], false);
        let mut lines = csv.split("\r\n");
        let header = lines.next().expect("header");
        assert!(!header.contains("source_ip"));
        assert!(!header.contains("user_agent"));
        assert!(!header.contains("session_reference"));
        assert!(!csv.contains("10.0.0.1"));
        assert!(csv.contains("\"a,b\""));
        assert!(csv.contains("'=HYPERLINK(\"\"x\"\")"));
        assert!(csv.contains("\"{\"\"note\"\":\"\"line1\\nline2\"\"}\""));
    }

    #[test]
    fn formulas_behind_leading_whitespace_or_fullwidth_signs_are_neutralised() {
        for value in [" =cmd", "  +1", "\u{ff1d}cmd", "\u{ff20}SUM"] {
            let csv = to_csv(&[json!({"actor_id": value})], false);
            let data = csv.split("\r\n").nth(1).expect("row");
            assert!(data.contains(&format!("'{value}")), "{value:?} -> {data}");
        }
        let plain = to_csv(&[json!({"actor_id": "a=b"})], false);
        assert!(plain.contains("a=b") && !plain.contains("'a=b"));
    }

    #[test]
    fn csv_includes_sensitive_columns_when_requested() {
        let csv = to_csv(&[event()], true);
        assert!(csv.starts_with("event_id,"));
        assert!(csv.contains("source_ip"));
        assert!(csv.contains("10.0.0.1/32"));
        assert!(csv.contains("\"Agent \"\"X\"\"\""));
    }

    #[test]
    fn csv_quotes_embedded_newlines_and_leaves_missing_cells_empty() {
        let rows = vec![json!({"event_id": 1, "actor_id": "x\ny"})];
        let csv = to_csv(&rows, false);
        let data = csv.split("\r\n").nth(1).expect("row");
        assert!(data.starts_with("1,"));
        assert!(csv.contains("\"x\ny\""));
    }

    #[test]
    fn format_parse_rejects_unknown_values() {
        assert_eq!(ExportFormat::parse(None), Some(ExportFormat::Json));
        assert_eq!(ExportFormat::parse(Some("csv")), Some(ExportFormat::Csv));
        assert_eq!(ExportFormat::parse(Some("xml")), None);
    }
}

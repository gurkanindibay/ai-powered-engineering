//! Validated, bounded filters for `GET /api/v1/audit/events` and `/audit/export`.
//!
//! Every filter is optional. A date range must be given as a complete pair
//! (`from` inclusive, `to` exclusive, RFC 3339), must be ordered, and may span at
//! most [`MAX_RANGE_DAYS`] days, so a query can never scan the whole audit trail
//! by date. All values are bound as SQL parameters; none is spliced into SQL.
use chrono::{DateTime, Duration, Utc};
use tokio_postgres::types::ToSql;

/// A filter value that failed validation; the HTTP layer maps it to 400.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct InvalidAuditFilter;

/// Longest date range a single audit query may cover.
pub const MAX_RANGE_DAYS: i64 = 92;
/// Longest accepted text filter value.
const MAX_TEXT_LEN: usize = 128;
/// Longest accepted action category.
const MAX_CATEGORY_LEN: usize = 32;
/// Outcomes stored by `audit_events.outcome`.
const OUTCOMES: [&str; 3] = ["SUCCESS", "DENIED", "FAILURE"];

/// Raw, unvalidated filter values as received in the query string.
#[derive(Debug, Default, Clone)]
pub struct RawAuditFilter {
    pub from: Option<String>,
    pub to: Option<String>,
    pub action: Option<String>,
    pub action_category: Option<String>,
    pub actor: Option<String>,
    pub outcome: Option<String>,
    pub resource_type: Option<String>,
    pub resource_id: Option<String>,
    pub scope_site_id: Option<String>,
}

/// Validated audit filter.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct AuditFilter {
    from: Option<DateTime<Utc>>,
    to: Option<DateTime<Utc>>,
    action: Option<String>,
    /// First segment of the action name, e.g. `PAYMENT` for `PAYMENT_REVERSED`.
    action_category: Option<String>,
    actor: Option<String>,
    outcome: Option<String>,
    resource_type: Option<String>,
    resource_id: Option<String>,
    scope_site_id: Option<i64>,
}

/// The site an event belongs to: its own tenant, else the site a platform event
/// names. Platform (null-site) events are only listed to platform callers.
pub const SCOPE_SITE_SQL: &str = "COALESCE(e.site_id, \
    CASE WHEN e.resource_type='sites' AND e.resource_id ~ '^[0-9]{1,18}$' THEN e.resource_id::bigint END, \
    CASE WHEN COALESCE(e.changes->>'site_id', e.changes->'after'->>'site_id', e.changes->'before'->>'site_id') ~ '^[0-9]{1,18}$' \
    THEN COALESCE(e.changes->>'site_id', e.changes->'after'->>'site_id', e.changes->'before'->>'site_id')::bigint END)";

/// Hides the table trigger's generic "period updated" row when the same request
/// already recorded what was done to the period (#2088).
pub const ONE_ROW_PER_ACTION_SQL: &str = " AND NOT (e.action='dues_periods.UPDATE' AND EXISTS \
    (SELECT 1 FROM audit_events x WHERE x.request_id=e.request_id \
     AND x.site_id IS NOT DISTINCT FROM e.site_id AND starts_with(x.action,'DUES_PERIOD_')))";

fn clean(value: &Option<String>, name: &str) -> Result<Option<String>, InvalidAuditFilter> {
    let Some(raw) = value else {
        return Ok(None);
    };
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Ok(None);
    }
    if trimmed.chars().count() > MAX_TEXT_LEN || trimmed.chars().any(char::is_control) {
        tracing::warn!(filter = name, "rejected audit filter value");
        return Err(InvalidAuditFilter);
    }
    Ok(Some(trimmed.to_string()))
}

fn instant(
    value: &Option<String>,
    name: &str,
) -> Result<Option<DateTime<Utc>>, InvalidAuditFilter> {
    let Some(text) = clean(value, name)? else {
        return Ok(None);
    };
    DateTime::parse_from_rfc3339(&text)
        .map(|moment| Some(moment.with_timezone(&Utc)))
        .map_err(|_| {
            tracing::warn!(filter = name, "rejected audit filter timestamp");
            InvalidAuditFilter
        })
}

impl AuditFilter {
    /// Validate raw query values.
    ///
    /// # Errors
    /// `InvalidAuditFilter` for an unbounded, inverted or over-long date range, an
    /// unknown outcome, a malformed category, or an oversized text value.
    pub fn parse(raw: &RawAuditFilter) -> Result<Self, InvalidAuditFilter> {
        let from = instant(&raw.from, "from")?;
        let to = instant(&raw.to, "to")?;
        match (from, to) {
            (None, None) => {}
            (Some(start), Some(end)) => {
                if end <= start || end - start > Duration::days(MAX_RANGE_DAYS) {
                    tracing::warn!("rejected audit date range: inverted or over-long");
                    return Err(InvalidAuditFilter);
                }
            }
            _ => {
                tracing::warn!("rejected audit date range: unbounded");
                return Err(InvalidAuditFilter);
            }
        }
        let outcome = clean(&raw.outcome, "outcome")?;
        if outcome
            .as_deref()
            .is_some_and(|value| !OUTCOMES.contains(&value))
        {
            return Err(InvalidAuditFilter);
        }
        let action_category = clean(&raw.action_category, "action_category")?;
        if action_category.as_deref().is_some_and(|value| {
            value.len() > MAX_CATEGORY_LEN || !value.chars().all(|c| c.is_ascii_alphanumeric())
        }) {
            return Err(InvalidAuditFilter);
        }
        Ok(Self {
            from,
            to,
            action: clean(&raw.action, "action")?,
            action_category,
            actor: clean(&raw.actor, "actor")?,
            outcome,
            resource_type: clean(&raw.resource_type, "resource_type")?,
            resource_id: clean(&raw.resource_id, "resource_id")?,
            scope_site_id: clean(&raw.scope_site_id, "scope_site_id")?
                .map(|text| text.parse::<i64>().map_err(|_| InvalidAuditFilter))
                .transpose()?,
        })
    }

    /// Filter values that are set, recorded on audit-access events.
    #[must_use]
    pub fn summary(&self) -> serde_json::Value {
        let mut map = serde_json::Map::new();
        if let (Some(from), Some(to)) = (self.from, self.to) {
            map.insert("from".into(), from.to_rfc3339().into());
            map.insert("to".into(), to.to_rfc3339().into());
        }
        for (key, value) in [
            ("action", &self.action),
            ("action_category", &self.action_category),
            ("actor", &self.actor),
            ("outcome", &self.outcome),
            ("resource_type", &self.resource_type),
            ("resource_id", &self.resource_id),
        ] {
            if let Some(text) = value {
                map.insert(key.into(), text.clone().into());
            }
        }
        if let Some(site) = self.scope_site_id {
            map.insert("scope_site_id".into(), site.into());
        }
        serde_json::Value::Object(map)
    }

    /// SQL predicates (each prefixed with ` AND `) and their bound values.
    ///
    /// Placeholders start at `$first`. The column predicates use the
    /// `(site_id, event_id)` index for tenant and cursor, with the V93
    /// `(site_id, occurred_at)` index for date ranges and V19's actor index.
    #[must_use]
    pub fn predicates(&self, first: usize) -> (String, Vec<Box<dyn ToSql + Sync + Send>>) {
        let mut sql = String::new();
        let mut values: Vec<Box<dyn ToSql + Sync + Send>> = Vec::new();
        let mut add = |clause: &str, value: Box<dyn ToSql + Sync + Send>| {
            values.push(value);
            let index = first + values.len() - 1;
            sql.push_str(" AND ");
            sql.push_str(&clause.replace("$#", &format!("${index}")));
        };
        if let (Some(from), Some(to)) = (self.from, self.to) {
            add("occurred_at >= $#", Box::new(from));
            add("occurred_at < $#", Box::new(to));
        }
        if let Some(action) = &self.action {
            add("action = $#", Box::new(action.clone()));
        }
        if let Some(category) = &self.action_category {
            // `PAYMENT` matches `PAYMENT_REVERSED`; `payments` matches `payments.INSERT`.
            add(
                "(action LIKE $#::text || '\\_%' OR action LIKE $#::text || '.%')",
                Box::new(category.clone()),
            );
        }
        if let Some(actor) = &self.actor {
            add("actor_id = $#", Box::new(actor.clone()));
        }
        if let Some(outcome) = &self.outcome {
            add("outcome = $#", Box::new(outcome.clone()));
        }
        if let Some(resource_type) = &self.resource_type {
            // Both spellings are one record type to a reader (#2088).
            let types = match resource_type.as_str() {
                "dues_period" | "dues_periods" => {
                    vec!["dues_period".to_string(), "dues_periods".to_string()]
                }
                other => vec![other.to_string()],
            };
            add("resource_type = ANY($#)", Box::new(types));
        }
        if let Some(resource_id) = &self.resource_id {
            add("resource_id = $#", Box::new(resource_id.clone()));
        }
        if let Some(site) = self.scope_site_id {
            add(&format!("{SCOPE_SITE_SQL} = $#"), Box::new(site));
        }
        (sql, values)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn raw(from: Option<&str>, to: Option<&str>) -> RawAuditFilter {
        RawAuditFilter {
            from: from.map(str::to_string),
            to: to.map(str::to_string),
            ..RawAuditFilter::default()
        }
    }

    #[test]
    fn empty_filter_is_valid_and_adds_no_predicates() {
        let filter = AuditFilter::parse(&RawAuditFilter::default()).expect("valid");
        let (sql, values) = filter.predicates(5);
        assert!(sql.is_empty());
        assert!(values.is_empty());
        assert_eq!(filter.summary(), serde_json::json!({}));
    }

    #[test]
    fn range_must_be_complete_ordered_and_bounded() {
        let ok = raw(Some("2026-01-01T00:00:00Z"), Some("2026-02-01T00:00:00Z"));
        assert!(AuditFilter::parse(&ok).is_ok());
        for bad in [
            raw(Some("2026-01-01T00:00:00Z"), None),
            raw(None, Some("2026-01-01T00:00:00Z")),
            raw(Some("2026-02-01T00:00:00Z"), Some("2026-01-01T00:00:00Z")),
            raw(Some("2026-01-01T00:00:00Z"), Some("2026-01-01T00:00:00Z")),
            raw(Some("2026-01-01T00:00:00Z"), Some("2026-06-01T00:00:00Z")),
            raw(Some("yesterday"), Some("2026-06-01T00:00:00Z")),
        ] {
            assert!(matches!(AuditFilter::parse(&bad), Err(InvalidAuditFilter)));
        }
        let exact = raw(Some("2026-01-01T00:00:00Z"), Some("2026-04-03T00:00:00Z"));
        assert!(AuditFilter::parse(&exact).is_ok(), "92 days is allowed");
    }

    #[test]
    fn outcome_category_and_text_are_validated() {
        let mut input = RawAuditFilter {
            outcome: Some("DENIED".into()),
            action_category: Some("PAYMENT".into()),
            ..RawAuditFilter::default()
        };
        let parsed = AuditFilter::parse(&input).expect("valid");
        assert_eq!(
            parsed.summary(),
            serde_json::json!({"action_category":"PAYMENT","outcome":"DENIED"})
        );
        let bad =
            |input: &RawAuditFilter| matches!(AuditFilter::parse(input), Err(InvalidAuditFilter));
        input.outcome = Some("MAYBE".into());
        assert!(bad(&input), "unknown outcome");
        input.outcome = None;
        input.action_category = Some("PAY%".into());
        assert!(bad(&input), "wildcard category");
        input.action_category = None;
        input.actor = Some("x".repeat(MAX_TEXT_LEN + 1));
        assert!(bad(&input), "oversized actor");
        input.actor = Some("a\nb".into());
        assert!(bad(&input), "control character");
    }

    #[test]
    fn site_scope_filter_accepts_only_numbers_and_stays_parameterised() {
        let site = |text: &str| RawAuditFilter {
            scope_site_id: Some(text.to_string()),
            ..RawAuditFilter::default()
        };
        assert!(AuditFilter::parse(&site("1 OR 1=1")).is_err());
        let (sql, values) = AuditFilter::parse(&site("14"))
            .expect("valid")
            .predicates(5);
        assert!(sql.ends_with("= $5"));
        assert_eq!(values.len(), 1);
    }

    #[test]
    fn predicates_number_placeholders_from_the_first_index() {
        let input = RawAuditFilter {
            action: Some("PAYMENT_REVERSED".into()),
            actor: Some("42".into()),
            resource_type: Some("payment_receipts".into()),
            ..RawAuditFilter::default()
        };
        let filter = AuditFilter::parse(&input).expect("valid");
        let (sql, values) = filter.predicates(5);
        assert_eq!(
            sql,
            " AND action = $5 AND actor_id = $6 AND resource_type = ANY($7)"
        );
        assert_eq!(values.len(), 3);
        assert_eq!(
            filter.summary(),
            serde_json::json!({"action":"PAYMENT_REVERSED","actor":"42","resource_type":"payment_receipts"})
        );
    }
}

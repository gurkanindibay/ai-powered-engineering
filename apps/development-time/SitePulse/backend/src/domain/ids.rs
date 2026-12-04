//! Pure entity identifier parsing and comparison helpers.

/// Parses a prefixed in-memory ID (`"site-1"`, `"unit-42"`) or bare numeric ID
/// (`"42"`) into a strictly positive PostgreSQL `BIGINT`.
pub fn parse_id_to_i64(s: &str) -> Option<i64> {
    const PREFIXES: [&str; 21] = [
        "site-", "unit-", "d-", "b-", "borc-", "person-", "kisi-", "blk-", "blok-", "sba-", "txn-",
        "cproj-", "cinst-", "cdis-", "usr-", "user-", "req-", "inv-", "match-", "ref-", "due-",
    ];
    let s = s.trim();
    let positive = |n: i64| if n > 0 { Some(n) } else { None };
    if let Ok(n) = s.parse::<i64>() {
        return positive(n);
    }
    PREFIXES
        .iter()
        .find_map(|p| s.strip_prefix(p))
        .and_then(|rest| rest.parse::<i64>().ok())
        .and_then(positive)
}

/// Two ids refer to the same entity. In-memory ids carry prefixes (`site-1`) while
/// PostgreSQL ids are bare integers (`1`), so compare their numeric forms too.
pub fn same_id(a: &str, b: &str) -> bool {
    let kind = |id: &str| {
        if id.starts_with("site-") {
            1
        } else if id.starts_with("unit-") || id.starts_with("d-") {
            2
        } else {
            0
        }
    };
    if kind(a) != 0 && kind(b) != 0 && kind(a) != kind(b) {
        return false;
    }
    if a == b {
        return true;
    }
    match (parse_id_to_i64(a), parse_id_to_i64(b)) {
        (Some(x), Some(y)) => x == y,
        _ => false,
    }
}

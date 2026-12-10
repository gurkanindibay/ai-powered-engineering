//! Accountant site assignment and case-specific contact access (RL-1, RL-4).

use chrono::{DateTime, Utc};

/// A manager-authorized contact access grant for one accountant and collection case.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ContactGrant<'a> {
    pub accountant_id: &'a str,
    pub site_id: &'a str,
    pub case_id: &'a str,
    pub valid_from: DateTime<Utc>,
    pub expires_at: DateTime<Utc>,
    pub revoked: bool,
}

/// Returns whether an accountant may access finance data for a site.
pub fn may_access_site(assigned_sites: &[&str], site_id: &str) -> bool {
    !site_id.is_empty() && assigned_sites.contains(&site_id)
}

/// Returns whether a current, matching grant permits contact data for a case.
/// A grant cannot replace the accountant's site assignment.
pub fn may_access_case_contacts(
    assigned_sites: &[&str],
    accountant_id: &str,
    site_id: &str,
    case_id: &str,
    grant: &ContactGrant<'_>,
    now: DateTime<Utc>,
) -> bool {
    may_access_site(assigned_sites, site_id)
        && !accountant_id.is_empty()
        && !case_id.is_empty()
        && grant.accountant_id == accountant_id
        && grant.site_id == site_id
        && grant.case_id == case_id
        && !grant.revoked
        && grant.valid_from <= now
        && now < grant.expires_at
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::Duration;

    #[test]
    fn only_assigned_sites_are_accessible() {
        let sites = ["site-1", "site-2", "site-3"];
        for site in sites {
            assert!(may_access_site(&sites, site));
        }
        assert!(!may_access_site(&sites, "site-4"));
        assert!(!may_access_site(&sites, ""));
    }

    #[test]
    fn contact_access_requires_a_current_matching_case_grant_and_assignment() {
        let now = DateTime::<Utc>::UNIX_EPOCH;
        let mut grant = ContactGrant {
            accountant_id: "accountant-1",
            site_id: "site-1",
            case_id: "case-1",
            valid_from: now,
            expires_at: now + Duration::minutes(1),
            revoked: false,
        };
        let allowed = |grant: &ContactGrant<'_>, at| {
            may_access_case_contacts(&["site-1"], "accountant-1", "site-1", "case-1", grant, at)
        };
        assert!(allowed(&grant, now));
        assert!(!allowed(&grant, now - Duration::seconds(1)));
        assert!(!allowed(&grant, grant.expires_at));
        assert!(!may_access_case_contacts(
            &[],
            "accountant-1",
            "site-1",
            "case-1",
            &grant,
            now
        ));
        assert!(!may_access_case_contacts(
            &["site-1"],
            "accountant-2",
            "site-1",
            "case-1",
            &grant,
            now
        ));
        assert!(!may_access_case_contacts(
            &["site-1"],
            "accountant-1",
            "site-1",
            "case-2",
            &grant,
            now
        ));
        grant.revoked = true;
        assert!(!allowed(&grant, now));
    }
}

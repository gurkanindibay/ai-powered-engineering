//! PostgreSQL tests of the management-company store operations.
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_portfolio_tests::/)' --run-ignored ignored-only`.

use sitepulse_backend::models::{AddMemberRequest, CreateCompanyRequest};
use sitepulse_backend::services::finance_common::FinanceError;
use sitepulse_backend::services::portfolio_service::PortfolioService;
use sitepulse_backend::state::AppState;

#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn when_a_company_delete_fails_midway_then_nothing_is_removed() {
    let database = crate::test_db::create("portfolio_delete").await;
    let state = AppState::with_pool(Some(database.pool.clone()));
    let service = PortfolioService::new(&state);
    let company = service
        .create_company(CreateCompanyRequest {
            name: "Atomic Ltd.".into(),
            tax_id: "0010180009".into(),
            tax_office: "Kadikoy".into(),
            address: None,
        })
        .await
        .expect("create company");
    let owner = database.owner.get().await.expect("owner connection");
    owner
        .batch_execute(&format!(
            "INSERT INTO management_company_members (company_id, user_ref) VALUES ({id}, 'u1');
             CREATE FUNCTION fail_delete() RETURNS trigger LANGUAGE plpgsql
                 AS $$ BEGIN RAISE EXCEPTION 'injected'; END $$;
             CREATE TRIGGER fail_delete BEFORE DELETE ON management_companies
                 FOR EACH ROW EXECUTE FUNCTION fail_delete();",
            id = company.id
        ))
        .await
        .expect("seed member and failure");
    let count = "SELECT COUNT(*) FROM management_company_members WHERE company_id = $1";

    assert!(matches!(
        service.delete_company(company.id).await,
        Err(FinanceError::Unavailable(_))
    ));
    let row = owner.query_one(count, &[&company.id]).await.expect("count");
    assert_eq!(row.get::<_, i64>(0), 1, "the member delete must roll back");
    assert_eq!(service.companies().await.len(), 1);

    owner
        .batch_execute("DROP TRIGGER fail_delete ON management_companies")
        .await
        .expect("remove failure");
    service.delete_company(company.id).await.expect("delete");
    let row = owner.query_one(count, &[&company.id]).await.expect("count");
    assert_eq!(row.get::<_, i64>(0), 0);
    assert!(service.companies().await.is_empty());

    service.options().await.expect("active managers query");
    drop(owner);
    database.drop_db().await;
}

// covers: SC-11-13-95
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn when_a_member_is_added_then_it_is_listed_and_can_be_removed() {
    let database = crate::test_db::create("portfolio_members").await;
    let state = AppState::with_pool(Some(database.pool.clone()));
    let service = PortfolioService::new(&state);
    let company = service
        .create_company(CreateCompanyRequest {
            name: "Members Ltd.".into(),
            tax_id: "0010180009".into(),
            tax_office: "Kadikoy".into(),
            address: None,
        })
        .await
        .expect("create company");
    for user_ref in ["legacy/42", "..", "987654"] {
        service
            .add_member(
                company.id,
                AddMemberRequest {
                    user_ref: user_ref.into(),
                },
            )
            .await
            .expect("add member");
    }
    let members = service.members(company.id).await.expect("list members");
    assert_eq!(members.len(), 3, "an unknown account stays listed");
    let slashed = members
        .iter()
        .find(|m| m.user_ref == "legacy/42")
        .expect("slash reference")
        .membership_id;

    assert!(
        matches!(
            service.remove_member(company.id + 1, slashed).await,
            Err(FinanceError::NotFound(_))
        ),
        "another company cannot remove the membership"
    );
    service
        .remove_member(company.id, slashed)
        .await
        .expect("remove member");
    let left = service.members(company.id).await.expect("list");
    assert_eq!(left.len(), 2);
    assert!(left.iter().all(|m| m.user_ref != "legacy/42"));
    assert!(matches!(
        service.remove_member(company.id, slashed).await,
        Err(FinanceError::NotFound(_))
    ));
    database.drop_db().await;
}

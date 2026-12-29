//! Capital-project apportionment: shares are confined to the project's site,
//! sum exactly to the budget, and the unit share summary reports exactly what
//! accrual charges.

use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::CapitalProjectService;
use sitepulse_backend::state::AppState;

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

fn unit(id: &str, site_id: &str, unit_number: i32, land_share: i32) -> IndependentUnit {
    IndependentUnit {
        id: id.to_string(),
        site_id: site_id.to_string(),
        block_id: "A".to_string(),
        unit_number,
        floor: 1,
        land_share,
        owner_user_id: None,
        tenant_user_id: None,
        virtual_iban: None,
        house_type: None,
        monthly_tariff_override: None,

        created_on: None,
    }
}

/// Replaces the seeded units with three units on `site-90` (land shares 1:1:1)
/// and two units on another tenant's `site-91`.
async fn state_with_two_sites() -> AppState {
    let state = AppState::new();
    {
        let mut inner = state.inner.write().await;
        inner.units = vec![
            unit("x-1", "site-90", 1, 1),
            unit("x-2", "site-90", 2, 1),
            unit("x-3", "site-90", 3, 1),
            unit("y-1", "site-91", 1, 5),
            unit("y-2", "site-91", 2, 5),
        ];
    }
    state
}

fn project_request(
    site_id: &str,
    title: &str,
    budget: &str,
    basis: AllocationBasis,
) -> CreateCapitalProjectRequest {
    CreateCapitalProjectRequest {
        site_id: Some(site_id.to_string()),
        title: title.to_string(),
        category: Some(CapitalProjectCategory::Other),
        description: None,
        total_budget: d(budget),
        allocation_basis: Some(basis),
        target_start_date: Some(crate::support::site_today()),
        target_completion_date: None,
        contractor_name: None,
        contractor_tax_no: None,
        contractor_iban: None,
        contract_amount: None,
        installments: Some(vec![CreateInstallmentItem {
            installment_number: 1,
            total_installments: 1,
            due_date: crate::support::site_today(),
            installment_budget: d(budget),
            percentage: Some(d("100.00")),
        }]),
    }
}

#[tokio::test]
// covers: SC-10-01-04
async fn when_owner_and_block_metadata_exist_then_share_uses_readable_labels() {
    let state = state_with_two_sites().await;
    {
        let mut inner = state.inner.write().await;
        let mut owner = inner.users[0].clone();
        owner.id = "person-41".into();
        owner.site_id = "site-90".into();
        owner.full_name = "Ayşe Kaya".into();
        owner.phone = "5551234567".into();
        inner.users.push(owner);
        inner.blocks.push(BlockDto {
            id: "7".into(),
            site_id: "site-90".into(),
            block_name: "A".into(),
            total_floors: 1,
        });
        inner.units[0].owner_user_id = Some("person-41".into());
        inner.units[0].block_id = "7".into();
    }
    let service = CapitalProjectService::new(state);
    let project = service
        .create_project(project_request(
            "site-90",
            "Facade",
            "100.00",
            AllocationBasis::EqualPerUnit,
        ))
        .await
        .unwrap();
    let shares = service.get_unit_capital_shares(&project.id).await.unwrap();
    assert_eq!(shares[0].owner_name, "Ayşe Kaya");
    assert_eq!(shares[0].block, "A Blok");
    assert_eq!(shares[0].unit_number, 1);
    assert_eq!(shares[0].owner_phone.as_deref(), Some("5551234567"));
    assert_eq!(shares[1].owner_name, "Kat Maliki");
    assert_eq!(shares[1].owner_phone, None);
}

#[tokio::test]
// covers: SC-10-02-01
async fn when_accruing_installment_then_only_project_site_units_are_charged() {
    let state = state_with_two_sites().await;
    let service = CapitalProjectService::new(state.clone());
    let project = service
        .create_project(project_request(
            "site-90",
            "Roof Repair",
            "100.00",
            AllocationBasis::ByLandShare,
        ))
        .await
        .unwrap();

    let res = service.accrue_installment(&project.id, 1).await.unwrap();
    assert_eq!(
        res.charged_units_count, 3,
        "site-91 units must not be charged for a site-90 project"
    );

    let inner = state.inner.read().await;
    let charged: Vec<(&str, Decimal)> = inner
        .dues
        .iter()
        .filter(|due| due.expense_type == ExpenseType::CapitalDues)
        .map(|due| (due.unit_id.as_str(), due.principal_amount))
        .collect();
    assert!(charged.iter().all(|(unit_id, _)| unit_id.starts_with("x-")));
    // 100.00 / 3: largest remainder gives the odd cent to the first equal claimant.
    assert_eq!(
        charged,
        vec![
            ("x-1", d("33.34")),
            ("x-2", d("33.33")),
            ("x-3", d("33.33"))
        ]
    );
}

#[tokio::test]
// covers: SC-10-01-01
async fn when_summarizing_shares_then_matches_accrued_amounts_and_sums_to_budget() {
    let state = state_with_two_sites().await;
    let service = CapitalProjectService::new(state.clone());
    let project = service
        .create_project(project_request(
            "site-90",
            "Facade Insulation",
            "1000.00",
            AllocationBasis::EqualPerUnit,
        ))
        .await
        .unwrap();
    service.accrue_installment(&project.id, 1).await.unwrap();

    let summary = service.get_unit_capital_shares(&project.id).await.unwrap();
    assert_eq!(summary.len(), 3);
    let total: Decimal = summary.iter().map(|s| s.total_project_share).sum();
    assert_eq!(
        total,
        d("1000.00"),
        "the summary previously skipped the remainder correction"
    );
    for row in &summary {
        assert_eq!(
            row.total_project_share, row.total_accrued,
            "unit {}",
            row.unit_id
        );
    }
}

#[tokio::test]
async fn when_summarizing_then_other_projects_dues_are_not_attributed() {
    let state = state_with_two_sites().await;
    let service = CapitalProjectService::new(state.clone());
    let first = service
        .create_project(project_request(
            "site-90",
            "Elevator Revision",
            "300.00",
            AllocationBasis::EqualPerUnit,
        ))
        .await
        .unwrap();
    let second = service
        .create_project(project_request(
            "site-90",
            "Garden Lighting",
            "60.00",
            AllocationBasis::EqualPerUnit,
        ))
        .await
        .unwrap();
    service.accrue_installment(&first.id, 1).await.unwrap();
    service.accrue_installment(&second.id, 1).await.unwrap();

    let summary = service.get_unit_capital_shares(&second.id).await.unwrap();
    for row in &summary {
        assert_eq!(
            row.total_accrued,
            d("20.00"),
            "unit {} picked up another project's dues",
            row.unit_id
        );
    }
}

#[tokio::test]
async fn when_units_have_negative_land_share_then_apportionment_is_rejected() {
    let state = AppState::new();
    {
        let mut inner = state.inner.write().await;
        inner.units = vec![unit("x-1", "site-90", 1, 2), unit("x-2", "site-90", 2, -1)];
    }
    let service = CapitalProjectService::new(state);
    let project = service
        .create_project(project_request(
            "site-90",
            "Boiler",
            "10.00",
            AllocationBasis::ByLandShare,
        ))
        .await
        .unwrap();
    assert!(service.accrue_installment(&project.id, 1).await.is_err());
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn when_site_has_archived_unit_then_capital_accrual_excludes_it_and_shares_sum_to_budget() {
    let test_db = crate::test_db::create("cap_archived_unit").await;
    let client = test_db.owner.get().await.expect("db connection");

    let site_row = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seeded site");
    let site_id_num: i64 = site_row.get("id");
    let site_id_str = site_id_num.to_string();

    // The seeded site has two units; add live units until it has three, so one can
    // be archived and the shares still have to be split across several live units.
    for extra in 1..=3 {
        let active: i64 = client
            .query_one(
                "SELECT COUNT(*) FROM units WHERE site_id = $1 AND deleted_at IS NULL",
                &[&site_id_num],
            )
            .await
            .expect("count active units")
            .get(0);
        if active >= 3 {
            break;
        }
        client
            .execute(
                "INSERT INTO units (site_id, block_id, unit_number, floor)
                 SELECT site_id, block_id, 900 + $2::int, floor FROM units
                  WHERE site_id = $1 AND deleted_at IS NULL ORDER BY id LIMIT 1",
                &[&site_id_num, &extra],
            )
            .await
            .expect("add a live unit");
    }
    let unit_rows = client
        .query(
            "SELECT id, land_share FROM units WHERE site_id = $1 AND deleted_at IS NULL ORDER BY id",
            &[&site_id_num],
        )
        .await
        .expect("active units");
    assert!(
        unit_rows.len() >= 3,
        "expected at least 3 active units in seeded site"
    );

    // Soft-delete the first unit
    let archived_unit_id: i64 = unit_rows[0].get("id");
    client
        .execute(
            "UPDATE units SET deleted_at = NOW() WHERE id = $1",
            &[&archived_unit_id],
        )
        .await
        .expect("soft-delete unit");

    // Build AppState backed by the test DB
    let mut state = AppState::new();
    state.pool = Some(test_db.pool.clone());

    // Populate in-memory units and owners so service can initialize project & fallback state
    {
        let mut inner = state.inner.write().await;
        for row in &unit_rows {
            let u_id: i64 = row.get("id");
            let ls: i32 = row.get("land_share");
            inner.units.push(IndependentUnit {
                id: u_id.to_string(),
                site_id: site_id_str.clone(),
                block_id: "A".to_string(),
                unit_number: u_id as i32,
                floor: 1,
                land_share: ls,
                owner_user_id: None,
                tenant_user_id: None,
                virtual_iban: None,
                house_type: None,
                monthly_tariff_override: None,
                created_on: None,
            });
        }
    }

    let service = CapitalProjectService::new(state);
    let budget_str = "35000.00";
    let req = project_request(
        &site_id_str,
        "Facade Renovation",
        budget_str,
        AllocationBasis::ByLandShare,
    );

    let project = service.create_project(req).await.expect("project created");
    service
        .accrue_installment(&project.id, 1)
        .await
        .expect("accrue installment 1");

    // Verify in DB
    let p_num: i64 = project.id.parse().expect("parsed project id");
    let liabilities = client
        .query(
            "SELECT unit_id, principal_amount FROM dues_liabilities WHERE capital_project_id = $1 AND installment_number = 1",
            &[&p_num],
        )
        .await
        .expect("accrued liabilities");

    // 1. Archived unit received no liability
    let billed_unit_ids: Vec<i64> = liabilities.iter().map(|r| r.get("unit_id")).collect();
    assert!(
        !billed_unit_ids.contains(&archived_unit_id),
        "archived unit {archived_unit_id} must not be charged"
    );

    // 2. All live units received a liability
    let expected_live_count = unit_rows.len() - 1;
    assert_eq!(
        liabilities.len(),
        expected_live_count,
        "every live unit must receive a liability"
    );

    // 3. Sum of liabilities across live units equals installment budget (105000 / 3 = 35000)
    let total_accrued: Decimal = liabilities
        .iter()
        .map(|r| r.get::<_, Decimal>("principal_amount"))
        .sum();
    let expected_installment_budget = d("35000.00");
    assert_eq!(
        total_accrued, expected_installment_budget,
        "sum of shares must equal installment budget exactly"
    );

    // A partial payment is counted in the owner table through the project link.
    let paid_unit: i64 = liabilities[0].get("unit_id");
    client
        .execute(
            "UPDATE dues_liabilities SET paid_amount = 10, paid_principal = 10
             WHERE capital_project_id = $1 AND unit_id = $2",
            &[&p_num, &paid_unit],
        )
        .await
        .expect("record a partial payment");
    let summaries = service
        .get_unit_capital_shares(&project.id)
        .await
        .expect("unit shares");
    let paid: Decimal = summaries.iter().map(|s| s.total_paid).sum();
    assert_eq!(paid, d("10.00"));

    test_db.drop_db().await;
}

#[tokio::test]
async fn when_unit_sold_then_previous_owner_share_is_reported() {
    let state = state_with_two_sites().await;
    {
        let mut inner = state.inner.write().await;
        let site_user_template = inner.users[0].clone();
        let mut prev_owner = site_user_template.clone();
        prev_owner.id = "101".to_string();
        prev_owner.site_id = "site-90".to_string();
        prev_owner.full_name = "Eski Malik".to_string();
        let mut new_owner = site_user_template;
        new_owner.id = "202".to_string();
        new_owner.site_id = "site-90".to_string();
        new_owner.full_name = "Yeni Malik".to_string();
        inner.users.push(prev_owner);
        inner.users.push(new_owner);
        inner.units[0].owner_user_id = Some("202".to_string());
    }
    let service = CapitalProjectService::new(state.clone());
    let project = service
        .create_project(project_request(
            "site-90",
            "Roof Waterproofing",
            "900.00",
            AllocationBasis::EqualPerUnit,
        ))
        .await
        .unwrap();
    service.accrue_installment(&project.id, 1).await.unwrap();
    {
        let mut inner = state.inner.write().await;
        for due in inner.dues.iter_mut() {
            if due.unit_id == "x-1"
                && due.expense_type == ExpenseType::CapitalDues
                && due.period.starts_with("Roof Waterproofing: ")
            {
                due.liable_person_id = Some(101);
            }
        }
    }

    let summary = service.get_unit_capital_shares(&project.id).await.unwrap();
    let unit_one = summary.iter().find(|s| s.unit_id == "x-1").unwrap();
    assert_eq!(unit_one.owner_name, "Yeni Malik");
    assert_eq!(unit_one.previous_owner_name.as_deref(), Some("Eski Malik"));
    assert_eq!(unit_one.previous_owner_share, d("300.00"));
    assert_eq!(unit_one.previous_owner_paid, Decimal::ZERO);
    assert_eq!(unit_one.total_project_share, d("300.00"));
    assert_eq!(unit_one.current_owner_remaining_debt, Decimal::ZERO);

    let unit_two = summary.iter().find(|s| s.unit_id == "x-2").unwrap();
    assert_eq!(unit_two.previous_owner_name, None);
    assert_eq!(unit_two.previous_owner_share, Decimal::ZERO);
    assert_eq!(unit_two.previous_owner_paid, Decimal::ZERO);
    assert_eq!(unit_two.current_owner_remaining_debt, d("300.00"));
}

#[tokio::test]
async fn when_unit_has_partial_previous_owner_or_multiple_former_owners() {
    let state = state_with_two_sites().await;
    {
        let mut inner = state.inner.write().await;
        let tmpl = inner.users[0].clone();
        for (id, name) in [
            ("101", "Birinci Malik"),
            ("102", "İkinci Malik"),
            ("202", "Mevcut Malik"),
        ] {
            let mut u = tmpl.clone();
            u.id = id.to_string();
            u.person_id = id.parse::<i64>().ok();
            u.site_id = "site-90".to_string();
            u.full_name = name.to_string();
            inner.users.push(u);
        }
        inner.units[0].owner_user_id = Some("202".to_string());
    }
    let service = CapitalProjectService::new(state.clone());
    let project = service
        .create_project(project_request(
            "site-90",
            "Boiler Upgrade",
            "900.00",
            AllocationBasis::EqualPerUnit,
        ))
        .await
        .unwrap();
    service.accrue_installment(&project.id, 1).await.unwrap();
    {
        let mut inner = state.inner.write().await;
        if let Some(due) = inner.dues.iter_mut().find(|d| {
            d.unit_id == "x-1"
                && d.expense_type == ExpenseType::CapitalDues
                && d.period.starts_with("Boiler Upgrade: ")
        }) {
            // Split into 100 previous owner 1 + 50 previous owner 2 + 150 current owner.
            let mut prev2 = due.clone();
            prev2.id = format!("{}-p2", due.id);
            prev2.principal_amount = d("50.00");
            prev2.paid_principal = d("20.00");
            prev2.total_amount = d("30.00");
            prev2.liable_person_id = Some(102);

            let mut curr = due.clone();
            curr.id = format!("{}-cur", due.id);
            curr.principal_amount = d("150.00");
            curr.paid_principal = d("30.00");
            curr.total_amount = d("120.00");
            curr.liable_person_id = Some(202);

            due.principal_amount = d("100.00");
            due.paid_principal = d("10.00");
            due.total_amount = d("90.00");
            due.liable_person_id = Some(101);
            for split in [&prev2, &curr] {
                inner
                    .capital_due_links
                    .insert(split.id.clone(), project.id.clone());
            }
            inner.dues.push(prev2);
            inner.dues.push(curr);
        }
    }

    let summary = service.get_unit_capital_shares(&project.id).await.unwrap();
    let unit_one = summary.iter().find(|s| s.unit_id == "x-1").unwrap();
    assert_eq!(unit_one.previous_owner_name, None);
    assert_eq!(unit_one.previous_owner_share, d("150.00"));
    assert_eq!(unit_one.previous_owner_paid, d("30.00"));
    assert_eq!(unit_one.total_paid, d("60.00"));
    assert_eq!(unit_one.current_owner_remaining_debt, d("120.00"));
}

#[tokio::test]
// covers: SC-10-02-92
// covers: SC-10-02-93
async fn when_an_installment_offsets_advances_then_the_result_reports_the_amount() {
    let state = state_with_two_sites().await;
    let service = CapitalProjectService::new(state.clone());
    let first = service
        .create_project(project_request(
            "site-90",
            "First",
            "300.00",
            AllocationBasis::EqualPerUnit,
        ))
        .await
        .unwrap();
    service.accrue_installment(&first.id, 1).await.unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.adjust_advance("x-1", "OWNER", d("25.50"));
    }
    let second = service
        .create_project(project_request(
            "site-90",
            "Second",
            "300.00",
            AllocationBasis::EqualPerUnit,
        ))
        .await
        .unwrap();
    let result = service.accrue_installment(&second.id, 1).await.unwrap();
    assert_eq!(result.advance_offset_amount, d("25.50"));
    assert_eq!(result.advance_offsets.len(), 1);
    assert_eq!(result.advance_offsets[0].amount, d("25.50"));
    assert_eq!(result.advance_offsets[0].debtor_type, "OWNER");
    assert!(result.message.starts_with("₺300,00 tutarındaki"));
    assert!(result.message.contains("₺25,50 tutarındaki avans"));
    assert!(result.message.contains("otomatik mahsup"));
    assert_eq!(
        state.inner.read().await.advance_of("x-1", "OWNER"),
        Decimal::ZERO
    );
}

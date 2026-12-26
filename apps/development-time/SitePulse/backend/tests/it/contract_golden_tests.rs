use chrono::NaiveDate;
use rust_decimal::Decimal;
use serde_json::Value;
use sitepulse_backend::domain::unit_state::{CommandKind, Occupancy, Ownership};
use sitepulse_backend::models::{
    DebtorType, OperatingBudgetUnitShare, UnitOccupancyStateResponse, UnitOccupantDto, UnitOwnerDto,
};

fn golden() -> Value {
    serde_json::from_str(include_str!(
        "../../../harness/fixtures/architecture_contract_golden.json"
    ))
    .expect("contract golden fixture is valid JSON")
}

#[test]
fn rust_occupancy_response_matches_shared_flutter_golden() {
    let response = UnitOccupancyStateResponse {
        unit_id: 7,
        ownership: Ownership::Owned,
        occupancy: Occupancy::TenantOccupied,
        owners: vec![UnitOwnerDto {
            person_id: 41,
            full_name: "Ada Lovelace".to_owned(),
            share_percentage: Decimal::new(4000, 2),
        }],
        occupant: Some(UnitOccupantDto {
            occupancy_id: 120,
            person_id: 87,
            full_name: "Grace Hopper".to_owned(),
            role: DebtorType::Tenant,
            start_date: NaiveDate::from_ymd_opt(2026, 4, 1).expect("valid fixture date"),
        }),
        allowed_commands: vec![CommandKind::MoveOut, CommandKind::ReplaceTenant],
        today: NaiveDate::from_ymd_opt(2026, 4, 2).expect("valid fixture date"),
    };

    assert_eq!(
        serde_json::to_value(response).expect("occupancy response serializes"),
        golden()["occupancy"]
    );
}

#[test]
fn rust_financial_response_matches_shared_flutter_golden() {
    let response = OperatingBudgetUnitShare {
        unit_id: "U-17".to_owned(),
        unit_label: "A/17".to_owned(),
        land_share: 40,
        annual_amount: Decimal::new(120000, 2),
        monthly_amount: Decimal::new(10000, 2),
    };

    assert_eq!(
        serde_json::to_value(response).expect("budget share serializes"),
        golden()["budget_unit_share"]
    );
}

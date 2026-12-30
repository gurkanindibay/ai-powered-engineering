//! Journey bug class: Turkish messages and PDFs use comma decimals and carry no
//! raw enum code (#2179 and earlier reruns).

use rust_decimal::Decimal;
use sitepulse_backend::models::{DebtorType, InterLedgerTransferRequest};
use sitepulse_backend::services::fiscal_year_pack_service::{
    capture_year_snapshot, unit_year_statement_pdf, year_end_pack,
};
use sitepulse_backend::services::receipt_document::TextDocument;
use sitepulse_backend::services::resident_statement_pdf;
use sitepulse_backend::services::PaymentTrackingService;
use sitepulse_backend::state::AppState;

use crate::billing_period_lifecycle_tests::{SITE, UNIT};
use crate::support::{pending, turkish_defects};

/// Every string a reader of the document sees.
fn document_lines(document: &TextDocument) -> Vec<&str> {
    let mut lines = vec![document.issuer.as_str(), &document.title, &document.footer];
    lines.extend(document.issuer_lines.iter().map(String::as_str));
    for section in &document.sections {
        lines.extend(section.heading.as_deref());
        for (label, value) in &section.rows {
            lines.extend([label.as_str(), value.as_str()]);
        }
        lines.extend(section.paragraphs.iter().map(String::as_str));
        if let Some(table) = &section.table {
            lines.extend(table.headers.iter().map(String::as_str));
            lines.extend(table.rows.iter().flatten().map(String::as_str));
        }
    }
    lines
}

fn defects_of(document: &TextDocument) -> Vec<String> {
    document_lines(document)
        .into_iter()
        .flat_map(turkish_defects)
        .collect()
}

fn assert_turkish(document: &TextDocument) {
    assert_eq!(
        defects_of(document),
        Vec::<String>::new(),
        "{}",
        document.title
    );
}

#[test]
fn the_detector_tells_codes_and_decimal_points_from_turkish_text() {
    for clean in [
        "₺1.500,00 Malik avansı",
        "10.10.2026 tarihli, 1.500 adet",
        "KMK 20. madde",
    ] {
        assert_eq!(turkish_defects(clean), Vec::<String>::new());
    }
    assert_eq!(turkish_defects("OWNER avansı").len(), 1);
    // Documented limit: a year-less date looks like a decimal amount.
    assert_eq!(turkish_defects("10.10 vadeli").len(), 1);
    assert_eq!(turkish_defects("Tutar: ₺1400.00").len(), 1);
}

async fn year_state() -> AppState {
    let state = crate::fiscal_year_pack_tests::year_fixture().await;
    let closed_at = state.now();
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "accountant@begonya.com",
        closed_at,
        sitepulse_backend::models::FiscalYearSnapshotStatus::Draft,
    )
    .await
    .expect("year snapshot");
    state
}

#[tokio::test]
async fn the_year_end_pack_and_unit_year_statement_read_in_turkish() {
    let state = year_state().await;
    let pack = year_end_pack(&state, SITE, 2026, None)
        .await
        .expect("year-end pack");
    assert_turkish(&pack.document);
    let budget_section = pack
        .document
        .sections
        .iter()
        .find(|section| section.heading.as_deref() == Some("7. Gelecek yıl işletme projesi"))
        .expect("year-end pack contains the next-year budget section");
    assert!(
        budget_section
            .rows
            .contains(&("Durum".to_string(), "Taslak".to_string())),
        "expected part 7 status row in Turkish, got {:?}",
        budget_section.rows
    );
    let unit = unit_year_statement_pdf(&state, SITE, 2026, UNIT)
        .await
        .expect("unit year statement");
    assert_turkish(&unit.document);
}

#[tokio::test]
async fn the_resident_account_statement_reads_in_turkish() {
    let state = crate::statement_access_tests::state_after_move_out().await;
    let statement = crate::statement_access_tests::staff_statement(&state).await;
    assert_turkish(&resident_statement_pdf::document(
        &statement,
        "Güneş Sitesi".to_string(),
    ));
}

#[tokio::test]
async fn a_refused_advance_transfer_names_the_account_in_turkish() {
    let state = AppState::new_with_test_fixtures();
    let error = PaymentTrackingService::new(state)
        .inter_ledger_transfer(InterLedgerTransferRequest {
            unit_id: "d-14".to_string(),
            amount: Decimal::new(99_999_900, 2),
            source_debtor: Some(DebtorType::Owner.as_str().to_string()),
            target_debtor: Some(DebtorType::Tenant.as_str().to_string()),
            site_id: Some("site-1".to_string()),
            note: None,
            operator_user_id: None,
        })
        .await
        .expect_err("more advance than the flat holds");
    let defects = turkish_defects(&error.to_string());
    pending(
        "#2179",
        if defects.is_empty() {
            Ok(())
        } else {
            Err(defects.join("; "))
        },
    );
}

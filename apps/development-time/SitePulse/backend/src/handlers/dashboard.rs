//! Resident dashboard and site manager overview (read-only views).

use super::*;
use crate::services::dues_ledger::DEBTOR_TENANT;
use crate::services::dues_periods::{older_debt_by_unit, period_sort_key};
use crate::services::ledger_application::is_advance_offset;
use crate::services::resident_statement::{self, DebtScope};

/// Names who paid a resident's debt on their behalf.
const PAID_BY_LABEL: &str = "Ödeyen";

fn site_ids_match(left: &str, right: &str) -> bool {
    left == right
        || matches!(
            (
                crate::domain::parse_id_to_i64(left),
                crate::domain::parse_id_to_i64(right)
            ),
            (Some(left_id), Some(right_id)) if left_id == right_id
        )
}

fn overdue_days(due_date: chrono::NaiveDate, today: chrono::NaiveDate, is_paid: bool) -> i32 {
    if is_paid {
        return 0;
    }

    (today - due_date).num_days().clamp(0, i64::from(i32::MAX)) as i32
}

/// (billed, collected) for one due in the period's collection stats.
///
/// Both sides use principal only: delay penalties are not part of the billed
/// amount, so counting a paid penalty as collected would push the collection
/// rate above 100%.
/// A flat is overdue when it owes from an earlier period, owes the selected
/// period and is past the effective due date, or has any other charge past due.
/// Not-yet-due debt is only open.
fn is_flat_overdue(
    is_paid: bool,
    days_overdue: i32,
    older_debt: Decimal,
    has_overdue_charge: bool,
) -> bool {
    older_debt > Decimal::ZERO || (!is_paid && days_overdue > 0) || has_overdue_charge
}

fn collection_amounts(principal: Decimal, paid_principal: Decimal) -> (Decimal, Decimal) {
    (principal, paid_principal.min(principal).max(Decimal::ZERO))
}

pub(crate) fn format_resident_transaction_display(m: &ReconciliationMatch) -> (String, String) {
    let note = m.notes.as_deref().unwrap_or("");
    let desc = &m.transaction.description;
    let desc_upper = desc.to_uppercase();
    let note_upper = note.to_uppercase();

    let is_card = desc_upper.contains("KART")
        || desc_upper.contains("CREDIT_CARD")
        || desc_upper.contains("CARD")
        || note_upper.contains("KART")
        || note_upper.contains("CREDIT_CARD");

    // Case 0: Settled dues via Advance Offset (Avans Mahsubu)
    if note.contains("mahsup") || note.contains("otomatik mahsup") {
        let title = if note.contains("Kısmi") || note.contains("kısmi") {
            "Kısmi Avans Mahsubu".to_string()
        } else {
            "Avans ile Aidat Tahsili".to_string()
        };
        let subtitle = note.to_string();
        return (title, subtitle);
    }

    // Case 1: Advance top-up (no eligible debt for the transfer).
    let named_period_advance = note.ends_with(NAMED_PERIOD_ADVANCE_NOTE_SUFFIX);
    if named_period_advance
        || note.contains("No outstanding debt")
        || note.contains("Aktif aidat borcu bulunmuyor")
        || note.contains("Aktif borç bulunmuyor")
        || (m.matched_due_id.is_none()
            && !note.contains("Settled")
            && (note.contains("advance payment") || note.contains("avans bakiyenize eklendi")))
    {
        let title = if is_card {
            "Kart ile Avans Yükleme".to_string()
        } else {
            "FAST ile Avans Yükleme".to_string()
        };
        let subtitle = if named_period_advance {
            note
        } else {
            "Aktif borç bulunmuyor • Avans bakiyenize aktarıldı"
        }
        .to_string();
        return (title, subtitle);
    }

    // Case 2: Settled dues (with or without surplus)
    if note.contains("Settled")
        || note.contains("aidat")
        || note.contains("Aidat")
        || m.matched_due_id.is_some()
        || desc_upper.contains("AIDAT")
    {
        let title = if is_card {
            "Kart ile Aidat Ödemesi".to_string()
        } else {
            "FAST ile Aidat Ödemesi".to_string()
        };

        let subtitle = if note.contains("surplus")
            || note.contains("artan")
            || note.contains("avans bakiyenize")
            || note.contains("avans bakiyesine")
        {
            // Support legacy English notes from queue: "100% Match via Virtual IBAN. Settled Eylül 2026; ₺60.67 surplus credited to advance payment."
            if let Some(settled_idx) = note.find("Settled ") {
                let after_settled = &note[settled_idx + 8..];
                let period = after_settled.split(';').next().unwrap_or("Dönem").trim();
                let surplus = if let Some(surplus_idx) = note.find(';') {
                    let after_semi = &note[surplus_idx + 1..];
                    after_semi.split(" surplus").next().unwrap_or("").trim()
                } else {
                    ""
                };
                let surplus_formatted = surplus.replace('.', ",");
                if !surplus_formatted.is_empty() {
                    format!(
                        "{} aidatı ödendi • {} avans bakiyenize aktarıldı",
                        period, surplus_formatted
                    )
                } else {
                    format!(
                        "{} aidatı ödendi • Kalan tutar avans bakiyenize aktarıldı",
                        period
                    )
                }
            } else if note.contains("aidatı ödendi") || note.contains("aidat borcu ödendi") {
                note.to_string()
            } else {
                "Aidat ödendi • Artan tutar avans bakiyenize aktarıldı".to_string()
            }
        } else if let Some(settled_idx) = note.find("Settled ") {
            let after_settled = &note[settled_idx + 8..];
            let period = after_settled.split(';').next().unwrap_or("Dönem").trim();
            format!("{} aidat borcu kapatıldı", period)
        } else if note.contains("aidat borcu kapatıldı")
            || note.contains("aidat borcu başarıyla kapatıldı")
        {
            note.to_string()
        } else {
            "Aidat borcu başarıyla kapatıldı".to_string()
        };

        (title, subtitle)
    }
    // Case 3: Other bank transfer
    else {
        let title = if is_card {
            "Kart ile Bakiye Yükleme".to_string()
        } else {
            "FAST ile Bakiye Yükleme".to_string()
        };
        let subtitle =
            if note.is_empty() || note.contains("Virtual IBAN") || note.contains("Sanal IBAN") {
                if is_card {
                    "Kredi kartı ödemesi başarıyla hesabınıza aktarıldı".to_string()
                } else {
                    "FAST transferi başarıyla hesabınıza aktarıldı".to_string()
                }
            } else {
                note.to_string()
            };
        (title, subtitle)
    }
}

/// The paid rows of a unit, newest first: one per collection receipt that has
/// not been reversed, whatever channel collected it, and one per advance offset
/// (no receipt number).
fn paid_transactions(
    inner: &crate::state::AppStateInner,
    unit: &IndependentUnit,
    viewer: Option<&str>,
    viewer_person_id: Option<i64>,
) -> Vec<AccountTransactionDto> {
    let approved: Vec<&ReconciliationMatch> = inner
        .reconciliation_queue
        .iter()
        .filter(|m| {
            m.matched_unit_id.as_deref() == Some(unit.id.as_str())
                && m.status == ReconciliationStatus::Approved
        })
        .collect();

    let mut receipts: Vec<&PaymentReceipt> =
        resident_statement::visible_receipts(inner, unit, viewer, viewer_person_id)
            .filter(|r| {
                r.receipt_type == LEDGER_KIND_COLLECTION
                    && !inner
                        .payment_receipts
                        .iter()
                        .any(|x| x.reverses_receipt_id == Some(r.id))
            })
            .collect();
    receipts.sort_by_key(|r| std::cmp::Reverse((r.issued_at, r.sequence_number)));

    let mut rows: Vec<(chrono::NaiveDate, AccountTransactionDto)> = receipts
        .into_iter()
        .map(|receipt| {
            // The bank match behind this receipt, when there is one, words the row.
            let channel_reference = receipt.channel_reference.as_deref();
            let matched = approved.iter().find(|m| {
                let txn = &m.transaction;
                !is_advance_offset(m)
                    && (txn.reference_no.as_deref() == Some(receipt.receipt_number.as_str())
                        || channel_reference.is_some_and(|r| {
                            r == txn.transaction_id || Some(r) == txn.reference_no.as_deref()
                        }))
            });
            let (title, subtitle) = match matched {
                Some(m) => format_resident_transaction_display(m),
                None => receipt_display(receipt),
            };
            let date = matched.map(|m| m.transaction.date).unwrap_or_else(|| {
                crate::services::finance_common::site_today_at(
                    inner,
                    &unit.site_id,
                    receipt.issued_at,
                )
            });
            // A resident also sees what another party paid on their debt:
            // name them, or the row reads as the resident's own payment.
            let paid_by_another = viewer.is_some_and(|role| match receipt.payer_person_id {
                Some(payer) => viewer_person_id != Some(payer),
                None => receipt.payer_role.as_str() != role,
            });
            let subtitle = if paid_by_another && !receipt.payer_name.is_empty() {
                format!("{subtitle} • {PAID_BY_LABEL}: {}", receipt.payer_name)
            } else {
                subtitle
            };
            let row = AccountTransactionDto {
                id: matched
                    .map(|m| m.transaction.transaction_id.clone())
                    .unwrap_or_else(|| receipt.receipt_number.clone()),
                title,
                subtitle,
                amount: receipt.total_amount,
                date: date.format("%d.%m.%Y").to_string(),
                is_credit: true,
                is_advance_offset: receipt.payment_channel == PaymentChannel::InterLedger,
                receipt_number: Some(receipt.receipt_number.clone()),
            };
            (date, row)
        })
        .collect();

    rows.extend(
        approved
            .iter()
            .rev()
            .filter(|m| {
                is_advance_offset(m)
                    && m.matched_due_id.as_deref().is_some_and(|due_id| {
                        resident_statement::may_view_liability(
                            inner,
                            due_id,
                            viewer,
                            viewer_person_id,
                        )
                    })
            })
            .map(|m| {
                let (title, subtitle) = format_resident_transaction_display(m);
                let row = AccountTransactionDto {
                    id: m.transaction.transaction_id.clone(),
                    title,
                    subtitle,
                    amount: m.transaction.amount,
                    date: m.transaction.date.format("%d.%m.%Y").to_string(),
                    is_credit: true,
                    is_advance_offset: true,
                    receipt_number: None,
                };
                (m.transaction.date, row)
            }),
    );
    // Stable, so rows of one day keep the order above.
    rows.sort_by_key(|(date, _)| std::cmp::Reverse(*date));
    rows.into_iter().map(|(_, row)| row).collect()
}

fn advance_offset_display(periods: &[&str]) -> (String, String) {
    let subtitle = if periods.is_empty() {
        "Avans bakiyenizden borca mahsup edildi; yeni ödeme değil".to_string()
    } else {
        format!(
            "{} borcu avans bakiyenizden karşılandı; yeni ödeme değil",
            periods.join(", ")
        )
    };
    ("Avanstan mahsup".to_string(), subtitle)
}

/// Title and subtitle of a receipt that no bank statement line stands behind.
fn receipt_display(receipt: &PaymentReceipt) -> (String, String) {
    let mut periods: Vec<&str> = Vec::new();
    for item in &receipt.allocation_breakdown {
        if !item.period.is_empty() && !periods.contains(&item.period.as_str()) {
            periods.push(&item.period);
        }
    }
    let method = match receipt.payment_channel {
        // A virman moves money the resident already paid in (#1751).
        PaymentChannel::InterLedger => return advance_offset_display(&periods),
        PaymentChannel::CreditCard | PaymentChannel::OnlinePayment => "Kart",
        PaymentChannel::Cash | PaymentChannel::ManualCash => "Nakit",
        PaymentChannel::Fast => "FAST",
        PaymentChannel::BankTransfer
        | PaymentChannel::BankStatement
        | PaymentChannel::VirtualIban => "Havale",
        PaymentChannel::Other => "Diğer Yöntem",
    };
    let settles_debt = receipt.allocated_principal + receipt.allocated_penalty > Decimal::ZERO;
    if !settles_debt {
        return (
            format!("{method} ile Avans Yükleme"),
            "Tutar avans bakiyenize aktarıldı".to_string(),
        );
    }
    let mut subtitle = if periods.is_empty() {
        "Aidat borcuna mahsup edildi".to_string()
    } else {
        format!("{} borcuna mahsup edildi", periods.join(", "))
    };
    if receipt.allocated_advance > Decimal::ZERO {
        subtitle.push_str(" • Artan tutar avans bakiyenize aktarıldı");
    }
    (format!("{method} ile Aidat Ödemesi"), subtitle)
}

// 1. Resident Dashboard Handler
pub async fn get_resident_dashboard(
    Path(unit_id): Path<String>,
    State(state): State<AppState>,
    ctx: crate::authorization::AuthzContext,
) -> impl IntoResponse {
    let calc_service = DuesCalculationService::new();
    // Read-only view: the global lock is taken for reading only and never held
    // across database I/O.
    let cached_unit = {
        let inner = state.inner.read().await;
        inner
            .units
            .iter()
            .find(|u| crate::auth::same_id(&u.id, &unit_id))
            .cloned()
    };

    let unit_opt = if let Some(u) = cached_unit {
        Some(u)
    } else if let Some(ref pool) = state.pool {
        crate::services::dashboard_service::find_unit_by_id(pool, &unit_id).await
    } else {
        None
    };

    let unit = match unit_opt {
        Some(u) => u,
        None => {
            return (
                StatusCode::NOT_FOUND,
                Json(serde_json::json!({
                    "status": "ERROR",
                    "message": format!("Unit '{}' not found in database", unit_id)
                })),
            )
                .into_response();
        }
    };

    // A failed lookup leaves the household state unknown until a successful refresh.
    let has_active_household =
        crate::services::occupancy_service::OccupancyService::new(state.clone())
            .has_active_household(&unit.site_id, &unit.id)
            .await
            .ok();

    // A GET never moves money: advance offsets run on the write paths
    // that create liabilities (accruals) through `settle_advances`.
    let inner = state.inner.read().await;

    let today = crate::services::finance_common::site_today(&inner, &unit.site_id);
    // Every figure below is limited to what this caller may see on the unit.
    let viewer_person_id =
        crate::auth::find_account(&inner.users, &ctx.claims.sub).and_then(|user| user.person_id);
    let viewer =
        resident_statement::caller_debtor_role(&inner, &ctx.claims, &unit, viewer_person_id);
    let scope = DebtScope::for_viewer(&inner, &unit, viewer, viewer_person_id, today);
    let unit_dues: Vec<&DuesLiability> = inner
        .dues
        .iter()
        .filter(|d| d.unit_id == unit_id && scope.as_ref().is_none_or(|s| s.includes(d)))
        .collect();
    let evaluated_dues: Vec<DuesLiability> = unit_dues
        .iter()
        .filter(|d| d.status.is_collectable())
        .map(|d| calc_service.calculate_delay_penalty((*d).clone(), today))
        .collect();

    let total_debt: Decimal = evaluated_dues.iter().map(|d| d.total_amount).sum();
    let is_overdue = evaluated_dues
        .iter()
        .any(|d| d.status == DebtStatus::Overdue);

    let month_state = |period: &str| {
        crate::services::finance_common::period_status_of(&inner, &unit.site_id, period)
    };
    let dues_dtos: Vec<DuesSummaryDto> = unit_dues
        .iter()
        .map(|d| {
            if d.status == DebtStatus::Paid {
                DuesSummaryDto {
                    id: d.id.clone(),
                    debtor_type: d.debtor_type.as_str().to_owned(),
                    period: d.period.clone(),
                    period_status: month_state(&d.period),
                    principal_amount: d.principal_amount,
                    delay_penalty: Decimal::ZERO,
                    paid_penalty: d.paid_penalty,
                    total_amount: d.total_amount,
                    due_date: d.due_date.to_string(),
                    days_overdue: 0,
                    status: "PAID".to_string(),
                }
            } else {
                let evaluated = calc_service.calculate_delay_penalty((*d).clone(), today);
                DuesSummaryDto {
                    id: evaluated.id.clone(),
                    debtor_type: evaluated.debtor_type.as_str().to_owned(),
                    period: evaluated.period.clone(),
                    period_status: month_state(&evaluated.period),
                    principal_amount: evaluated.principal_amount,
                    delay_penalty: evaluated.delay_penalty,
                    paid_penalty: evaluated.paid_penalty,
                    total_amount: evaluated.total_amount,
                    due_date: evaluated.due_date.to_string(),
                    days_overdue: overdue_days(evaluated.fee_due_date(), today, false),
                    status: format!("{:?}", evaluated.status).to_uppercase(),
                }
            }
        })
        .collect();

    let site_name = inner
        .sites
        .iter()
        .find(|s| s.id == unit.site_id)
        .map(|s| s.name.clone())
        .unwrap_or_else(|| "Site".to_string());
    let site_title = format!(
        "{} • {}",
        site_name,
        inner.unit_label(&unit.block_id, unit.unit_number)
    );
    let advance_payment = scope
        .as_ref()
        .map_or_else(|| inner.advance_total(&unit_id), DebtScope::advance);

    let jointly_liable_total = scope
        .as_ref()
        .map_or(Decimal::ZERO, DebtScope::jointly_liable_total);

    // 1. Collected payments and advance offsets, as far as this caller may see them.
    let mut transactions = paid_transactions(&inner, &unit, viewer, viewer_person_id);

    // 2. If dues are unpaid/pending, show current dues as debit (negative)
    for due in &evaluated_dues {
        if due.delay_penalty > Decimal::ZERO {
            // Principal dues row
            transactions.push(AccountTransactionDto {
                id: due.id.clone(),
                title: due_transaction_title(&due.period, due.expense_type),
                subtitle: due_subtitle(due.fee_due_date(), today),
                amount: due.principal_amount,
                date: due.due_date.format("%d.%m.%Y").to_string(),
                is_credit: false,
                is_advance_offset: false,
                receipt_number: None,
            });
            // Itemized KMK delay penalty row
            transactions.push(AccountTransactionDto {
                id: format!("{}-penalty", due.id),
                title: "Yasal gecikme tazminatı".to_string(),
                subtitle: format!("{} · aylık %5 (KMK m.20)", due.period),
                amount: due.delay_penalty,
                date: today.format("%d.%m.%Y").to_string(),
                is_credit: false,
                is_advance_offset: false,
                receipt_number: None,
            });
        } else {
            transactions.push(AccountTransactionDto {
                id: due.id.clone(),
                title: due_transaction_title(&due.period, due.expense_type),
                subtitle: due_subtitle(due.fee_due_date(), today),
                amount: due.total_amount,
                date: due.due_date.format("%d.%m.%Y").to_string(),
                is_credit: false,
                is_advance_offset: false,
                receipt_number: None,
            });
        }
    }

    // Capital dues are the owner's debt. A resident's balance comes from the
    // scoped liabilities; only staff read the unit-wide database total.
    let may_view_capital_dues =
        ctx.claims.role != Role::HomeResident && viewer != Some(DEBTOR_TENANT);
    let mut capital_dues: Vec<CapitalDuesSummaryDto> = if may_view_capital_dues {
        inner
            .capital_projects
            .iter()
            .filter(|project| crate::auth::same_id(&project.site_id, &unit.site_id))
            .filter_map(|project| {
                let project_dues: Vec<_> = unit_dues
                    .iter()
                    .filter(|due| {
                        due.status != DebtStatus::Cancelled
                            && inner.capital_due_links.get(&due.id) == Some(&project.id)
                    })
                    .collect();
                let outstanding: Decimal = project_dues
                    .iter()
                    .filter(|due| due.status.is_collectable())
                    .map(|due| crate::services::dues_ledger::outstanding(due))
                    .sum();
                // An active project stays reachable after its installments
                // are paid, so the coming ones can still be read (#1782).
                let listed = outstanding > Decimal::ZERO
                    || (!project_dues.is_empty()
                        && project.status == crate::models::CapitalProjectStatus::Active);
                listed.then(|| CapitalDuesSummaryDto {
                    project_id: project.id.clone(),
                    project_title: project.title.clone(),
                    outstanding_balance: outstanding,
                })
            })
            .collect()
    } else {
        Vec::new()
    };
    let my_units = crate::services::resident_units::viewer_units(
        &inner,
        &ctx.claims,
        &unit.site_id,
        viewer_person_id,
        today,
    );
    let announcements =
        crate::services::announcement_service::site_announcements(&inner, &unit.site_id);
    let latest_announcement = announcements.items.first();
    let announcement_title = latest_announcement.map(|a| a.title.clone());
    let announcement_content = latest_announcement.map(|a| a.body.clone());
    let announcement_count = announcements.count;
    drop(inner);

    if may_view_capital_dues && viewer.is_none() {
        if let Some(pool) = &state.pool {
            match crate::services::dashboard_service::fetch_unit_capital_dues(
                pool,
                &unit.site_id,
                &unit_id,
            )
            .await
            {
                Ok(rows) => capital_dues = rows,
                Err(_) => {
                    return (
                        StatusCode::SERVICE_UNAVAILABLE,
                        Json(
                            json!({"status": "ERROR", "message": "Capital balance is unavailable"}),
                        ),
                    )
                        .into_response();
                }
            }
        }
    }

    let response = ResidentDashboardDto {
        has_active_household,
        unit_id: unit.id,
        site_title,
        total_debt,
        is_overdue,
        dues: dues_dtos,
        announcement_title,
        announcement_content,
        announcement_count,
        virtual_iban: unit.virtual_iban,
        advance_payment,
        jointly_liable_total,
        transactions,
        capital_dues,
        my_units,
    };

    (StatusCode::OK, Json(response)).into_response()
}

/// Returns the comprehensive overview for the Site Manager:
/// Managed site details, collection summary, available periods, and list of flats with dues status.
pub async fn get_site_overview(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Query(mut query): Query<crate::models::SiteOverviewQuery>,
    claims: Option<axum::Extension<crate::auth::Claims>>,
) -> impl IntoResponse {
    if let Err(denied) = scope.pin_opt(&mut query.site_id) {
        return denied.json().into_response();
    }
    let own_site_only = || -> Vec<String> {
        scope
            .own_site()
            .filter(|s| !s.is_empty())
            .map(|s| vec![s.to_string()])
            .unwrap_or_default()
    };
    let accessible_site_ids = if scope.is_platform() {
        None
    } else if let Some(axum::Extension(ref c)) = claims {
        match crate::security::user(&state, &c.sub).await {
            Ok(user) => {
                match crate::services::profile_service::held_profiles(&state, &user).await {
                    Ok(profiles) => {
                        let mut ids: Vec<String> = profiles
                            .into_iter()
                            .filter(|p| p.role == Role::SiteManager)
                            .map(|p| p.site_id)
                            .collect();
                        if let Some(own) = scope.own_site() {
                            if !own.is_empty() && !ids.iter().any(|id| site_ids_match(id, own)) {
                                ids.push(own.to_string());
                            }
                        }
                        Some(ids)
                    }
                    Err(err) => return err.into_response(),
                }
            }
            Err(err) => {
                tracing::warn!(
                    error = ?err,
                    "Failed to load user for site switcher; falling back to scope site"
                );
                Some(own_site_only())
            }
        }
    } else {
        Some(own_site_only())
    };
    // Read-only: no advance offset (that used to settle every tenant's dues on
    // each overview load, under the global write lock).
    let inner = state.inner.read().await;

    // 1. Resolve site
    let site = if let Some(ref s_id) = query.site_id {
        inner
            .sites
            .iter()
            .find(|s| site_ids_match(&s.id, s_id))
            .cloned()
    } else {
        inner
            .sites
            .iter()
            .find(|s| {
                inner
                    .units
                    .iter()
                    .filter(|u| site_ids_match(&u.site_id, &s.id))
                    .count()
                    >= 12
            })
            .or_else(|| {
                inner.sites.iter().find(|s| {
                    inner
                        .units
                        .iter()
                        .any(|u| site_ids_match(&u.site_id, &s.id))
                })
            })
            .or_else(|| inner.sites.first())
            .cloned()
    };

    let site_id = site.as_ref().map(|s| s.id.clone()).unwrap_or_default();
    let site_name = site.as_ref().map(|s| s.name.clone()).unwrap_or_default();
    let city = site
        .as_ref()
        .map(crate::models::Site::display_city)
        .unwrap_or_default();
    let address = site.as_ref().map(|s| s.address.clone()).unwrap_or_default();

    // 2. Resolve manager name & email
    // The elected manager once a site records elections (TM-2).
    let today = crate::services::management_term_service::today_for(&state, &inner, &site_id);
    let elected = crate::services::management_term_service::role_holders(
        &inner,
        &site_id,
        Role::SiteManager,
        today,
    );
    let (manager_name, manager_email) = elected
        .first()
        .copied()
        .or_else(|| {
            inner.users.iter().find(|u| {
                (!site_id.is_empty() && site_ids_match(&u.site_id, &site_id))
                    && (u.email.contains("yonetici") || u.email.contains("manager"))
            })
        })
        .map(|u| (u.full_name.clone(), u.email.clone()))
        .unwrap_or_else(|| ("Site Yöneticisi".to_string(), String::new()));

    // 3. Collect available periods for this site from dues_periods and dues
    let mut available_periods: Vec<String> = Vec::new();
    let site_unit_ids: Vec<String> = inner
        .units
        .iter()
        .filter(|u| site_ids_match(&u.site_id, &site_id))
        .map(|u| u.id.clone())
        .collect();

    for p in &inner.dues_periods {
        if site_ids_match(&p.site_id, &site_id) && !available_periods.contains(&p.period_name) {
            available_periods.push(p.period_name.clone());
        }
    }

    for due in &inner.dues {
        if (site_unit_ids.contains(&due.unit_id) || site_unit_ids.is_empty())
            && !available_periods.contains(&due.period)
        {
            available_periods.push(due.period.clone());
        }
    }

    available_periods.sort_by_key(|p| std::cmp::Reverse(period_sort_key(p)));

    let selected_period = query
        .period
        .unwrap_or_else(|| available_periods.first().cloned().unwrap_or_default());
    let today = crate::services::finance_common::site_today(&inner, &site_id);

    // 4. Available sites list for site switcher (scoped to caller, deduplicated by site id)
    let mut available_sites: Vec<crate::models::SiteSummaryBriefDto> = Vec::new();
    for s in &inner.sites {
        let allowed = match accessible_site_ids.as_deref() {
            None => true,
            Some(ids) => ids.iter().any(|id| site_ids_match(&s.id, id)),
        };
        if !allowed {
            continue;
        }
        if !available_sites
            .iter()
            .any(|existing| site_ids_match(&existing.id, &s.id))
        {
            let count = inner
                .units
                .iter()
                .filter(|u| site_ids_match(&u.site_id, &s.id))
                .count();
            let s_city = s.display_city();
            available_sites.push(crate::models::SiteSummaryBriefDto {
                id: s.id.clone(),
                name: s.name.clone(),
                city: s_city,
                address: s.address.clone(),
                total_units: count,
            });
        }
    }

    // 5. Gather flats for this site (deduplicated by block and unit_number)
    let matching_units: Vec<_> = {
        let mut seen_units = std::collections::HashSet::new();
        let mut deduped = Vec::new();

        for u in &inner.units {
            let matches_site = site_ids_match(&u.site_id, &site_id);
            if matches_site {
                let clean_blk = resolve_overview_block_code(&inner.blocks, &site_id, &u.block_id);
                if seen_units.insert((clean_blk, u.unit_number)) {
                    deduped.push(u.clone());
                }
            }
        }
        deduped
    };

    let mut flats = Vec::new();
    let mut total_expected = Decimal::ZERO;
    let mut total_collected = Decimal::ZERO;
    let mut total_overdue = Decimal::ZERO;
    let mut total_advance = Decimal::ZERO;
    let mut paid_count = 0;
    let mut overdue_count = 0;

    let older_debts = older_debt_by_unit(&inner.dues, &selected_period);
    let collection_calculator = DuesCalculationService::new();
    for unit in &matching_units {
        let resident_name = unit
            .tenant_user_id
            .as_ref()
            .and_then(|uid| {
                inner
                    .users
                    .iter()
                    .find(|u| &u.id == uid)
                    .map(|u| u.full_name.clone())
            })
            .or_else(|| {
                unit.owner_user_id.as_ref().and_then(|uid| {
                    inner
                        .users
                        .iter()
                        .find(|u| &u.id == uid)
                        .map(|u| u.full_name.clone())
                })
            })
            .or_else(|| {
                inner
                    .unit_payer_names
                    .get(&unit.id)
                    .and_then(|names| names.first().cloned())
            })
            // Empty when nobody is registered: clients show their own empty state.
            .unwrap_or_default();

        // Find dues for this unit in the selected period
        let unit_dues: Vec<&DuesLiability> = inner
            .dues
            .iter()
            .filter(|d| {
                d.unit_id == unit.id
                    && d.period == selected_period
                    && d.status != DebtStatus::Cancelled
            })
            .collect();
        let advance = inner.advance_total(&unit.id);
        // The site total also carries money held for a former owner or tenant;
        // the flat shows only what its current holders have.
        total_advance += advance + inner.held_advance_total(&unit.id);

        let (amount_due, billed_amount, collected_amount, is_paid, days_overdue, paid_date_str) =
            if !unit_dues.is_empty() {
                let mut sum_amount_due = Decimal::ZERO;
                let mut sum_billed = Decimal::ZERO;
                let mut sum_collected = Decimal::ZERO;
                let mut all_paid = true;
                let mut max_days_overdue = 0;

                for due in &unit_dues {
                    let (billed, collected) =
                        collection_amounts(due.principal_amount, due.paid_principal);
                    let is_p = due.status == DebtStatus::Paid;
                    let days_o = overdue_days(due.fee_due_date(), today, is_p);
                    sum_amount_due += due.total_amount;
                    sum_billed += billed;
                    sum_collected += collected;
                    if !is_p {
                        all_paid = false;
                    }
                    if days_o > max_days_overdue {
                        max_days_overdue = days_o;
                    }
                }
                let p_date = if all_paid {
                    Some("Ödendi".to_string())
                } else {
                    None
                };
                (
                    sum_amount_due,
                    sum_billed,
                    sum_collected,
                    all_paid,
                    max_days_overdue,
                    p_date,
                )
            } else {
                (Decimal::ZERO, Decimal::ZERO, Decimal::ZERO, true, 0, None)
            };

        let older_debt = older_debts
            .get(unit.id.as_str())
            .copied()
            .unwrap_or_default();
        if billed_amount > Decimal::ZERO {
            total_expected += billed_amount;
            total_collected += collected_amount;
            if is_paid {
                paid_count += 1;
            } else {
                // Despite its wire name, this is the period's open amount, due or not.
                total_overdue += amount_due;
            }
        }

        let effective_block = resolve_overview_block_code(&inner.blocks, &site_id, &unit.block_id);

        let mut collectable_due_ids = std::collections::BTreeMap::<String, Vec<String>>::new();
        for due in unit_dues.iter().filter(|due| due.status.is_collectable()) {
            collectable_due_ids
                .entry(due.debtor_type.as_str().to_string())
                .or_default()
                .push(due.id.clone());
        }
        let overdue_debtor_types: Vec<String> = inner
            .dues
            .iter()
            .filter(|d| {
                d.unit_id == unit.id && d.status.is_collectable() && d.fee_due_date() < today
            })
            .map(|d| d.debtor_type.as_str().to_string())
            .collect::<std::collections::BTreeSet<_>>()
            .into_iter()
            .collect();
        if is_flat_overdue(
            is_paid,
            days_overdue,
            older_debt,
            !overdue_debtor_types.is_empty(),
        ) {
            overdue_count += 1;
        }
        let mut open_debts_by_role = std::collections::BTreeMap::new();
        let mut open_debtor_names = std::collections::BTreeSet::new();
        let mut open_debtors = std::collections::BTreeMap::new();
        for due in inner
            .dues
            .iter()
            .filter(|due| due.unit_id == unit.id && crate::services::finance_common::is_open(due))
        {
            let evaluated = collection_calculator.calculate_delay_penalty(due.clone(), today);
            let outstanding = crate::services::dues_ledger::outstanding(&evaluated);
            *open_debts_by_role
                .entry(due.debtor_type.as_str().to_string())
                .or_insert(Decimal::ZERO) += outstanding;
            let name = crate::services::finance_common::liability_name(&inner, unit, due);
            let person_id = due.liable_person_id.or_else(|| {
                crate::services::finance_common::liability_user(&inner, unit, due)
                    .and_then(|user| user.person_id)
            });
            let key = (due.debtor_type.as_str().to_string(), person_id);
            let entry = open_debtors
                .entry(key)
                .or_insert_with(|| crate::models::OpenFlatDebtor {
                    debtor_type: due.debtor_type.as_str().to_string(),
                    person_id,
                    name: name.clone(),
                    amount: Decimal::ZERO,
                    overdue_amount: Decimal::ZERO,
                    due_ids: Vec::new(),
                });
            entry.amount += outstanding;
            if due.fee_due_date() < today {
                entry.overdue_amount += outstanding;
            }
            entry.due_ids.push(due.id.clone());
            open_debtor_names.insert(name);
        }
        let owner_name = unit
            .owner_user_id
            .as_ref()
            .and_then(|uid| inner.users.iter().find(|u| &u.id == uid))
            .map(|u| u.full_name.clone())
            .unwrap_or_default();
        flats.push(crate::models::SiteFlatStatusDto {
            id: unit.id.clone(),
            block: effective_block,
            unit_no: unit.unit_number,
            resident_name,
            has_owner: unit.owner_user_id.is_some(),
            owner_name,
            amount_due,
            billed_amount,
            collected_amount,
            days_overdue,
            is_paid,
            paid_date_str,
            virtual_iban: unit.virtual_iban.clone(),
            advance_balance: advance,
            older_debt,
            open_debts_by_role,
            open_debtors: open_debtors.into_values().collect(),
            open_debtor_names: open_debtor_names.into_iter().collect(),
            overdue_debtor_types,
            registered_payer_names: inner
                .unit_payer_names
                .get(&unit.id)
                .cloned()
                .unwrap_or_default(),
            house_type: unit.house_type.clone(),
            collectable_due_ids,
        });
    }

    flats.sort_by_key(|f| (f.block.clone(), f.unit_no));

    let total_units_count = flats.len();
    let collection_percentage = if total_expected > Decimal::ZERO {
        let ratio = (total_collected / total_expected) * Decimal::from(100);
        ratio
            .to_string()
            .split('.')
            .next()
            .unwrap_or("0")
            .parse::<u32>()
            .unwrap_or(0)
    } else {
        100
    };

    let summary = crate::models::SiteCollectionSummaryDto {
        total_expected,
        total_collected,
        total_overdue_with_interest: total_overdue,
        total_advance_balance: total_advance,
        paid_units_count: paid_count,
        overdue_units_count: overdue_count,
        total_units_count,
        collection_percentage,
    };

    let guidance = if inner.sites.is_empty() {
        Some("Sistemde kayıtlı bir site bulunmuyor. Yeni bir site ve blok yapısı oluşturarak başlayabilirsiniz.".to_string())
    } else if matching_units.is_empty() {
        Some("Bu sitede henüz kayıtlı daire veya kat maliki bulunmuyor. Sakin ekleme menüsünden dairelerinizi tanımlayabilirsiniz.".to_string())
    } else if available_periods.is_empty() {
        Some("Bu site için henüz bir aidat dönemi tahakkuk ettirilmemiş. 'Aidat Tahakkuk Ettir' işlemiyle ilk dönemi başlatabilirsiniz.".to_string())
    } else {
        None
    };

    let response = crate::models::SiteOverviewResponse {
        site_id,
        site_name,
        city,
        address,
        manager_name,
        manager_email,
        selected_period,
        available_periods,
        available_sites,
        summary,
        flats,
        guidance,
    };

    (
        StatusCode::OK,
        Json(serde_json::to_value(response).unwrap()),
    )
        .into_response()
}

fn resolve_overview_block_code(
    blocks: &[crate::models::BlockDto],
    site_id: &str,
    blk_id: &str,
) -> String {
    if let Some(block) = blocks
        .iter()
        .find(|b| site_ids_match(&b.site_id, site_id) && crate::auth::same_id(&b.id, blk_id))
        // Intentional fallback: block ids are globally unique in PostgreSQL, so an
        // id match still identifies the block if a unit's site_id was migrated/stale.
        .or_else(|| blocks.iter().find(|b| crate::auth::same_id(&b.id, blk_id)))
    {
        return crate::services::site_admin_service::block_code(&block.block_name);
    }

    match blk_id {
        "1" | "blok-A" => "A".to_string(),
        "2" | "blok-B" => "B".to_string(),
        "3" | "blok-C" => "C".to_string(),
        "4" | "blok-D" => "D".to_string(),
        _ => {
            let clean = blk_id
                .to_uppercase()
                .replace("BLOK", "")
                .replace(['-', '_', ' '], "")
                .trim()
                .to_string();
            if clean.is_empty() {
                blk_id.to_string()
            } else {
                clean
            }
        }
    }
}

/// The ledger row title of a charge: capital installments already name their
/// project and installment, so "Aidatı" is only appended to monthly dues.
fn due_transaction_title(period: &str, expense_type: crate::models::ExpenseType) -> String {
    match expense_type {
        crate::models::ExpenseType::CapitalDues => period.to_string(),
        _ => format!("{period} Aidatı"),
    }
}

/// The history wording of one open charge: only its own due day makes it late,
/// never another charge of the flat (#2084).
fn due_subtitle(due_day: chrono::NaiveDate, today: chrono::NaiveDate) -> String {
    if due_day < today {
        "Gecikmeli Aidat Borcu"
    } else {
        "Ödeme Bekleniyor"
    }
    .to_string()
}

#[cfg(test)]
mod tests {
    use super::{
        collection_amounts, due_transaction_title, is_flat_overdue, overdue_days,
        resolve_overview_block_code, site_ids_match,
    };
    use crate::models::ExpenseType;
    use chrono::NaiveDate;
    use rust_decimal::Decimal;

    #[test]
    fn capital_installment_title_keeps_the_project_label_without_aidati() {
        assert_eq!(
            due_transaction_title(
                "Exterior Facade Insulation: Taksit 1/3",
                ExpenseType::CapitalDues
            ),
            "Exterior Facade Insulation: Taksit 1/3"
        );
        assert_eq!(
            due_transaction_title("Eylül 2026", ExpenseType::OperationalDues),
            "Eylül 2026 Aidatı"
        );
    }

    #[test]
    fn unpaid_due_calculates_days_from_its_due_date() {
        let due_date = NaiveDate::from_ymd_opt(2026, 10, 15).expect("valid test date");
        let today = NaiveDate::from_ymd_opt(2026, 11, 11).expect("valid test date");

        assert_eq!(overdue_days(due_date, today, false), 27);
    }

    #[test]
    fn only_past_due_or_older_debt_makes_a_flat_overdue() {
        let none = rust_decimal::Decimal::ZERO;
        assert!(
            !is_flat_overdue(false, 0, none, false),
            "open but not yet due"
        );
        assert!(is_flat_overdue(false, 1, none, false));
        assert!(!is_flat_overdue(true, 0, none, false));
        assert!(is_flat_overdue(true, 0, rust_decimal::Decimal::ONE, false));
        assert!(
            is_flat_overdue(true, 0, none, true),
            "past-due charge of another period"
        );
    }

    #[test]
    fn paid_or_not_yet_due_items_have_no_overdue_days() {
        let due_date = NaiveDate::from_ymd_opt(2026, 11, 11).expect("valid test date");
        let tomorrow = NaiveDate::from_ymd_opt(2026, 11, 12).expect("valid test date");

        assert_eq!(overdue_days(due_date, tomorrow, true), 0);
        assert_eq!(overdue_days(tomorrow, due_date, false), 0);
    }

    #[test]
    fn fully_paid_due_remains_in_period_collection_totals() {
        let (billed, collected) = collection_amounts(Decimal::from(1400), Decimal::from(1400));

        assert_eq!(billed, Decimal::from(1400));
        assert_eq!(collected, Decimal::from(1400));
    }

    #[test]
    fn site_id_matching_does_not_treat_unparseable_ids_as_equal() {
        assert!(site_ids_match("site-1", "site-1"));
        assert!(!site_ids_match("site-alpha", "site-beta"));
        assert!(site_ids_match("site-1", "1"));
    }

    #[test]
    fn collected_never_exceeds_the_billed_principal() {
        let (billed, collected) = collection_amounts(Decimal::from(1400), Decimal::from(1450));

        assert_eq!(collected, billed);
    }

    #[test]
    fn overview_block_code_uses_block_record_name_instead_of_numeric_id() {
        let blocks = vec![
            crate::models::BlockDto {
                id: "1".to_string(),
                site_id: "1".to_string(),
                block_name: "A Blok".to_string(),
                total_floors: 5,
            },
            crate::models::BlockDto {
                id: "4".to_string(),
                site_id: "4".to_string(),
                block_name: "A Blok".to_string(),
                total_floors: 4,
            },
            crate::models::BlockDto {
                id: "5".to_string(),
                site_id: "4".to_string(),
                block_name: "B Blok".to_string(),
                total_floors: 4,
            },
        ];

        // Database auto-increment id "4" for site 4's "A Blok" must resolve to "A", not legacy "D".
        assert_eq!(resolve_overview_block_code(&blocks, "4", "4"), "A");
        assert_eq!(resolve_overview_block_code(&blocks, "4", "5"), "B");
    }

    #[test]
    fn overview_block_code_falls_back_when_no_block_record_exists() {
        assert_eq!(resolve_overview_block_code(&[], "1", "1"), "A");
        assert_eq!(resolve_overview_block_code(&[], "1", "4"), "D");
        assert_eq!(resolve_overview_block_code(&[], "1", "blok-B"), "B");
        assert_eq!(resolve_overview_block_code(&[], "1", "C Blok"), "C");
    }

    #[tokio::test]
    async fn site_admin_overview_endpoint_resolves_non_first_site_block_name() {
        use axum::body::to_bytes;
        use axum::extract::{Query, State};
        use axum::http::StatusCode;
        use axum::response::IntoResponse;

        let state = crate::state::AppState::new();
        {
            let mut inner = state.inner.write().await;
            inner.sites.push(crate::models::Site {
                id: "4".to_string(),
                name: "F7 Test Site".to_string(),
                city: String::new(),
                address: "Test Addr".to_string(),
                slug: "f7-test-site".to_string(),
                status: crate::models::SiteStatus::Active,
                plan_type: crate::models::PlanType::Standard,
                license_end_date: chrono::NaiveDate::from_ymd_opt(2027, 12, 31)
                    .expect("valid date"),
                timezone: "Europe/Istanbul".to_string(),
                proration_enabled: false,
                auto_close_enabled: false,
                auto_close_day: 10,
                max_open_periods: 2,
                fiscal_year_start_month: 1,
                fiscal_year_start_effective_on: None,
                tax_id: None,
                tax_office: None,
            });
            inner.blocks.push(crate::models::BlockDto {
                id: "4".to_string(),
                site_id: "4".to_string(),
                block_name: "A Blok".to_string(),
                total_floors: 4,
            });
            inner.units.push(crate::models::IndependentUnit {
                id: "72".to_string(),
                site_id: "4".to_string(),
                block_id: "4".to_string(),
                unit_number: 1,
                floor: 1,
                land_share: 10,
                owner_user_id: None,
                tenant_user_id: None,
                virtual_iban: None,
                house_type: Some("3+1".to_string()),
                monthly_tariff_override: None,
                created_on: None,
            });
        }

        let scope = crate::tenancy::TenantScope::Site {
            site_id: "4".to_string(),
            unit_id: None,
        };
        let query = crate::models::SiteOverviewQuery {
            site_id: Some("4".to_string()),
            period: None,
        };
        let res = super::get_site_overview(State(state), scope, Query(query), None)
            .await
            .into_response();
        assert_eq!(res.status(), StatusCode::OK);
        let bytes = to_bytes(res.into_body(), usize::MAX)
            .await
            .expect("response body");
        let body: serde_json::Value = serde_json::from_slice(&bytes).expect("json body");
        let flats = body["flats"].as_array().expect("flats array");
        assert_eq!(flats.len(), 1);
        assert_eq!(flats[0]["block"], "A");
        assert_eq!(flats[0]["unit_no"], 1);
    }
}

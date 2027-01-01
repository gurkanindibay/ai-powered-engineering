//! Central heating cost sharing, SPEC-009 R11 (verify the split rule).
//!
//! A heating period has a total cost and a consumption share (default 70%).
//! Meter readings give each unit's consumption; the fixed part is split by
//! the period's allocation key (default floor area in m²). Approval stores the shares and accrues
//! one operational liability per unit for its occupant.

use crate::services::dues_accrual_service::primary_debtor;
use chrono::Utc;
use rust_decimal::Decimal;
use sitepulse_domain::domain::flat_key;

use crate::domain::heat_share::{split, HeatInput};
use crate::finance_book::col;
use crate::models::*;
use crate::services::finance_common::*;
use crate::services::finance_store::FinanceStore;
use crate::state::{AppState, AppStateInner};

pub const DEFAULT_CONSUMPTION_PERCENT: i64 = 70;
pub const HEAT_NOTE: &str = "Paylaşım: toplam giderin tüketim payı ısı pay ölçer okumalarına, kalanı seçilen paylaşım anahtarına (m², arsa payı veya eşit) göre dağıtılır. Oranlar Merkezi Isıtma ve Sıhhi Sıcak Su Giderlerinin Paylaştırılmasına İlişkin Yönetmelik'e göre doğrulanmalıdır.";

pub const HEAT_ALLOCATION_KEYS: [&str; 3] = ["AREA_M2", "LAND_SHARE", "EQUAL"];

/// The due period of a heating share: prefixed once with the debt type, never
/// repeated when the period label already names it (UX11-6).
fn heating_period_label(label: &str) -> String {
    let trimmed = label.trim();
    if crate::services::dues_ledger::fold_turkish(trimmed).contains("isinma") {
        trimmed.to_string()
    } else {
        format!("Isınma {trimmed}")
    }
}

fn parse_key(key: Option<&str>) -> FinanceResult<String> {
    let key = key.unwrap_or("AREA_M2").trim().to_uppercase();
    if !HEAT_ALLOCATION_KEYS.contains(&key.as_str()) {
        return Err(invalid(format!(
            "allocation_key must be one of {}",
            HEAT_ALLOCATION_KEYS.join(", ")
        )));
    }
    Ok(key)
}

fn parse_percent(percent: Option<Decimal>) -> FinanceResult<Decimal> {
    let percent = percent.unwrap_or_else(|| Decimal::from(DEFAULT_CONSUMPTION_PERCENT));
    if percent < Decimal::ZERO || percent > Decimal::ONE_HUNDRED || percent.scale() > 2 {
        return Err(invalid(
            "consumption_share_percent must be between 0 and 100",
        ));
    }
    Ok(percent)
}

/// A unit's floor area in hundredths of a square metre, the integer split weight.
pub fn area_weight_m2(inner: &AppStateInner, unit_id: &str) -> Option<u64> {
    use rust_decimal::prelude::ToPrimitive;
    inner
        .finance
        .unit_floor_areas
        .iter()
        .find(|a| crate::auth::same_id(&a.unit_id, unit_id))
        .and_then(|a| (a.floor_area_m2 * Decimal::ONE_HUNDRED).to_u64())
}

pub fn missing_area_message(labels: &[String]) -> String {
    format!(
        "m² paylaşımı için alan bilgisi eksik daireler: {}",
        labels.join(", ")
    )
}

/// A unit as the split sees it: its database id and what the keys weigh it by.
#[derive(Clone)]
struct HeatUnit {
    id: String,
    label: String,
    land_share: Option<i32>,
}

pub fn missing_land_share_message(labels: &[String]) -> String {
    format!(
        "Arsa payı paylaşımı için arsa payı eksik daireler: {}",
        labels.join(", ")
    )
}

/// The weight of each unit under `key`.
fn key_weights(inner: &AppStateInner, key: &str, units: &[HeatUnit]) -> FinanceResult<Vec<u64>> {
    match key {
        "EQUAL" => Ok(vec![1; units.len()]),
        "AREA_M2" => {
            let missing: Vec<String> = units
                .iter()
                .filter(|u| area_weight_m2(inner, &u.id).is_none())
                .map(|u| u.label.clone())
                .collect();
            if !missing.is_empty() {
                return Err(conflict(missing_area_message(&missing)));
            }
            Ok(units
                .iter()
                .filter_map(|u| area_weight_m2(inner, &u.id))
                .collect())
        }
        _ => {
            let weights: Vec<Option<u64>> = units
                .iter()
                .map(|u| u.land_share.and_then(|s| u64::try_from(s).ok()))
                .collect();
            let missing: Vec<String> = units
                .iter()
                .zip(&weights)
                .filter(|(_, weight)| weight.is_none())
                .map(|(u, _)| u.label.clone())
                .collect();
            if !missing.is_empty() {
                return Err(conflict(missing_land_share_message(&missing)));
            }
            Ok(weights.into_iter().flatten().collect())
        }
    }
}

fn missing_reading_labels(
    required_units: &[(String, String)],
    shares: &[HeatShareView],
) -> Vec<String> {
    required_units
        .iter()
        .filter(|(unit_id, _)| {
            !shares.iter().any(|share| {
                !share.reading_missing && crate::auth::same_id(&share.unit_id, unit_id)
            })
        })
        .map(|(_, label)| label.clone())
        .collect()
}

fn readings_of(inner: &AppStateInner, period_id: i64) -> Vec<HeatMeterReading> {
    let mut r: Vec<HeatMeterReading> = inner
        .finance
        .heat_readings
        .iter()
        .filter(|r| r.period_id == period_id)
        .cloned()
        .collect();
    r.sort_by(|a, b| a.unit_id.cmp(&b.unit_id));
    r
}

/// Draft shares for every unit of the site. A unit without a reading carries
/// its share of the remaining (fixed) part, consumes nothing and is flagged.
/// Nothing is returned before the first reading.
fn preview(
    inner: &AppStateInner,
    period: &HeatCostPeriod,
    site_units: &[HeatUnit],
) -> FinanceResult<Vec<HeatShareView>> {
    let readings = readings_of(inner, period.id);
    if readings.is_empty() {
        return Ok(Vec::new());
    }
    let mut units = site_units.to_vec();
    units.sort_by(|a, b| a.id.cmp(&b.id));
    let read: Vec<Option<&HeatMeterReading>> = units
        .iter()
        .map(|u| {
            readings
                .iter()
                .find(|r| crate::auth::same_id(&r.unit_id, &u.id))
        })
        .collect();
    // LAND_SHARE keeps the weight stored with each reading (it can be typed).
    let weights = if period.allocation_key == "LAND_SHARE" {
        units
            .iter()
            .zip(&read)
            .map(|(u, r)| {
                let weight = r.map(|r| r.area_weight).or(u.land_share).unwrap_or(0);
                u64::try_from(weight).unwrap_or(0)
            })
            .collect()
    } else {
        key_weights(inner, &period.allocation_key, &units)?
    };
    let inputs: Vec<HeatInput> = read
        .iter()
        .zip(weights)
        .map(|(r, area_weight)| HeatInput {
            area_weight,
            previous_reading: r.map_or(Decimal::ZERO, |r| r.previous_reading),
            current_reading: r.map_or(Decimal::ZERO, |r| r.current_reading),
        })
        .collect();
    let shares = split(period.total_cost, period.consumption_share_percent, &inputs)
        .map_err(|e| invalid(e.to_string()))?;
    Ok(units
        .iter()
        .zip(read)
        .zip(shares)
        .map(|((u, r), s)| HeatShareView {
            unit_label: label_of(inner, &u.id),
            unit_id: u.id.clone(),
            consumption: r.map_or(Decimal::ZERO, |r| r.current_reading - r.previous_reading),
            fixed_amount: s.fixed,
            consumption_amount: s.consumption,
            total_amount: s.total(),
            due_id: None,
            reading_missing: r.is_none(),
        })
        .collect())
}

fn view(
    inner: &AppStateInner,
    period: &HeatCostPeriod,
    site_units: &[HeatUnit],
) -> FinanceResult<HeatPeriodView> {
    let mut warning = None;
    let mut shares: Vec<HeatShareView> = if period.status == "APPROVED" {
        inner
            .finance
            .heat_shares
            .iter()
            .filter(|s| s.period_id == period.id)
            .map(|s| HeatShareView {
                unit_label: label_of(inner, &s.unit_id),
                unit_id: s.unit_id.clone(),
                consumption: inner
                    .finance
                    .heat_readings
                    .iter()
                    .find(|r| r.period_id == period.id && r.unit_id == s.unit_id)
                    .map(|r| r.current_reading - r.previous_reading)
                    .unwrap_or(Decimal::ZERO),
                fixed_amount: s.fixed_amount,
                consumption_amount: s.consumption_amount,
                total_amount: s.total_amount,
                due_id: s.due_id.clone(),
                reading_missing: false,
            })
            .collect()
    } else {
        match preview(inner, period, site_units) {
            Ok(shares) => shares,
            Err(error) => {
                warning = Some(error.to_string());
                Vec::new()
            }
        }
    };
    shares.sort_by(|a, b| flat_key(&a.unit_label).cmp(&flat_key(&b.unit_label)));
    Ok(HeatPeriodView {
        warning,
        ownerless_unit_ids: Vec::new(),
        period: period.clone(),
        readings: readings_of(inner, period.id),
        shares,
        legal_note: HEAT_NOTE.to_string(),
    })
}

pub struct HeatShareService {
    store: FinanceStore,
}

impl HeatShareService {
    pub fn new(state: &AppState) -> Self {
        Self {
            store: FinanceStore::new(state),
        }
    }

    pub async fn create_period(
        &self,
        caller: &Caller,
        req: CreateHeatPeriodRequest,
    ) -> FinanceResult<HeatPeriodView> {
        let label = non_empty(&req.label, 3, "label")?;
        money(req.total_cost, "total_cost")?;
        if req.period_end < req.period_start {
            return Err(invalid("Dönem bitişi başlangıçtan önce olamaz."));
        }
        if req.due_date < req.period_end {
            return Err(invalid("Son ödeme tarihi dönem bitişinden önce olamaz."));
        }
        let percent = parse_percent(req.consumption_share_percent)?;
        let allocation_key = parse_key(req.allocation_key.as_deref())?;
        // Refuses a split the units cannot carry before anything is stored.
        let units = self.units_of(&caller.site_id).await?;
        self.store
            .read(|inner| key_weights(inner, &allocation_key, &units))
            .await?;
        let duplicate =
            self.store
                .read(|inner| {
                    inner.finance.heat_periods.iter().any(|p| {
                        crate::auth::same_id(&p.site_id, &caller.site_id) && p.label == label
                    })
                })
                .await;
        if duplicate {
            return Err(conflict(format!("A heating period '{}' exists", label)));
        }
        let period = HeatCostPeriod {
            id: 0,
            site_id: caller.site_id.clone(),
            label,
            period_start: req.period_start,
            period_end: req.period_end,
            total_cost: req.total_cost,
            consumption_share_percent: percent,
            allocation_key,
            due_date: req.due_date,
            status: "DRAFT".into(),
            approved_by: None,
            approved_at: None,
            created_by: caller.actor(),
            created_at: Utc::now(),
        };
        let saved = self.store.insert(period, col::heat_periods).await?;
        self.store.read(|inner| view(inner, &saved, &units)).await
    }

    /// The site's units, keyed by the database ids when there is a database.
    async fn units_of(&self, site_id: &str) -> FinanceResult<Vec<HeatUnit>> {
        let inventory = self
            .store
            .unit_inventory(site_id)
            .await
            .map_err(FinanceError::from)?;
        Ok(self
            .store
            .read(|inner| match &inventory {
                Some(rows) => rows
                    .iter()
                    .map(|row| HeatUnit {
                        id: row.id.clone(),
                        label: row.label(),
                        land_share: Some(row.land_share),
                    })
                    .collect(),
                None => site_units(inner, site_id)
                    .map(|unit| HeatUnit {
                        id: unit.id.clone(),
                        label: unit_label(inner, unit),
                        land_share: Some(unit.land_share.max(1)),
                    })
                    .collect(),
            })
            .await)
    }

    /// The per-unit split of an unsaved period. No readings exist yet, so the
    /// consumption part follows the key too; nothing is stored.
    pub async fn preview_period(
        &self,
        caller: &Caller,
        req: PreviewHeatPeriodRequest,
    ) -> FinanceResult<HeatPreviewView> {
        money(req.total_cost, "total_cost")?;
        let percent = parse_percent(req.consumption_share_percent)?;
        let key = parse_key(req.allocation_key.as_deref())?;
        let units = self.units_of(&caller.site_id).await?;
        let weights = self
            .store
            .read(|inner| key_weights(inner, &key, &units))
            .await?;
        let inputs: Vec<HeatInput> = weights
            .into_iter()
            .map(|area_weight| HeatInput {
                area_weight,
                previous_reading: Decimal::ZERO,
                current_reading: Decimal::ZERO,
            })
            .collect();
        let mut shares: Vec<HeatShareView> = units
            .into_iter()
            .zip(split(req.total_cost, percent, &inputs).map_err(|e| invalid(e.to_string()))?)
            .map(|(unit, share)| HeatShareView {
                unit_id: unit.id,
                unit_label: unit.label,
                consumption: Decimal::ZERO,
                fixed_amount: share.fixed,
                consumption_amount: share.consumption,
                total_amount: share.total(),
                due_id: None,
                reading_missing: false,
            })
            .collect();
        shares.sort_by(|a, b| flat_key(&a.unit_label).cmp(&flat_key(&b.unit_label)));
        Ok(HeatPreviewView {
            total_amount: shares.iter().map(|s| s.total_amount).sum(),
            shares,
        })
    }

    pub async fn unit_areas(&self, site_id: &str) -> FinanceResult<Vec<UnitFloorAreaView>> {
        let units = self.units_of(site_id).await?;
        Ok(self
            .store
            .read(|inner| {
                units
                    .into_iter()
                    .map(
                        |HeatUnit {
                             id: unit_id,
                             label: unit_label,
                             ..
                         }| UnitFloorAreaView {
                            floor_area_m2: inner
                                .finance
                                .unit_floor_areas
                                .iter()
                                .find(|a| crate::auth::same_id(&a.unit_id, &unit_id))
                                .map(|a| a.floor_area_m2),
                            unit_id,
                            unit_label,
                        },
                    )
                    .collect()
            })
            .await)
    }

    pub async fn set_unit_area(
        &self,
        caller: &Caller,
        req: SetUnitFloorAreaRequest,
    ) -> FinanceResult<Vec<UnitFloorAreaView>> {
        let area = req.floor_area_m2;
        if area <= Decimal::ZERO || area >= Decimal::from(1_000_000) || area.scale() > 2 {
            return Err(invalid(
                "floor_area_m2 must be positive with at most 2 decimals",
            ));
        }
        // Ownership comes from the same site inventory the reads use (PostgreSQL when
        // configured), never from the in-memory mirror, whose ids can differ.
        let unit_id = self
            .units_of(&caller.site_id)
            .await?
            .into_iter()
            .map(|unit| unit.id)
            .find(|unit_id| crate::auth::same_id(unit_id, &req.unit_id))
            .ok_or_else(|| not_found(format!("Unit {} not found in this site", req.unit_id)))?;
        let id = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .unit_floor_areas
                    .iter()
                    .find(|a| crate::auth::same_id(&a.unit_id, &unit_id))
                    .map_or(0, |a| a.id)
            })
            .await;
        let record = UnitFloorArea {
            id,
            site_id: caller.site_id.clone(),
            unit_id,
            floor_area_m2: area,
        };
        self.store.upsert(record, col::unit_floor_areas).await?;
        self.unit_areas(&caller.site_id).await
    }

    async fn find(&self, site_id: &str, id: i64) -> FinanceResult<HeatCostPeriod> {
        self.store
            .read(|inner| {
                inner
                    .finance
                    .heat_periods
                    .iter()
                    .find(|p| p.id == id && crate::auth::same_id(&p.site_id, site_id))
                    .cloned()
            })
            .await
            .ok_or_else(|| not_found(format!("Heating period {} not found", id)))
    }

    pub async fn periods(&self, site_id: &str) -> FinanceResult<Vec<HeatPeriodView>> {
        let units = self.units_of(site_id).await?;
        self.store
            .read(|inner| {
                inner
                    .finance
                    .heat_periods
                    .iter()
                    .filter(|p| crate::auth::same_id(&p.site_id, site_id))
                    .map(|p| view(inner, p, &units))
                    .collect()
            })
            .await
    }

    pub async fn period(&self, site_id: &str, id: i64) -> FinanceResult<HeatPeriodView> {
        let p = self.find(site_id, id).await?;
        let units = self.units_of(site_id).await?;
        let mut shown = self.store.read(|inner| view(inner, &p, &units)).await?;
        // Flagged on the share list, not only when approval is refused. This adds two
        // queries to a draft read; revisit if period views get polled.
        if p.status == "DRAFT" && shown.warning.is_none() {
            if let Some((unit_ids, message)) = self
                .ownerless_refusal(site_id, &shown.shares, &units)
                .await?
            {
                shown.ownerless_unit_ids = unit_ids;
                shown.warning = Some(message);
            }
        }
        Ok(shown)
    }

    /// Why nothing can be charged: flats with a share but nobody to owe it.
    async fn ownerless_refusal(
        &self,
        site_id: &str,
        shares: &[HeatShareView],
        units: &[HeatUnit],
    ) -> FinanceResult<Option<(Vec<String>, String)>> {
        let tenanted = self.store.tenanted_units(site_id).await?;
        let owned = self.store.owned_units(site_id).await?;
        let ownerless: Vec<&HeatUnit> = shares
            .iter()
            .filter(|s| s.total_amount > Decimal::ZERO)
            .filter(|s| {
                !owned
                    .iter()
                    .chain(&tenanted)
                    .any(|id| crate::auth::same_id(id, &s.unit_id))
            })
            .filter_map(|s| units.iter().find(|u| u.id == s.unit_id))
            .collect();
        if ownerless.is_empty() {
            return Ok(None);
        }
        let ids = ownerless.iter().map(|u| u.id.clone()).collect();
        let labels: Vec<&str> = ownerless.iter().map(|u| u.label.as_str()).collect();
        Ok(Some((
            ids,
            format!(
                "Kayıtlı malik veya sakini olmayan daireler var: {}. Onaylamadan önce bu dairelere malik veya sakin ekleyin.",
                labels.join(", ")
            ),
        )))
    }

    /// Records (or replaces) the readings of a draft period.
    pub async fn record_readings(
        &self,
        caller: &Caller,
        id: i64,
        req: RecordReadingsRequest,
    ) -> FinanceResult<HeatPeriodView> {
        let period = self.find(&caller.site_id, id).await?;
        if period.status != "DRAFT" {
            return Err(conflict("Readings of an approved period cannot change"));
        }
        let units = self.units_of(&caller.site_id).await?;
        for input in req.readings {
            if input.current_reading < input.previous_reading
                || input.previous_reading < Decimal::ZERO
            {
                return Err(invalid(format!(
                    "Unit {}: the current reading is below the previous one",
                    input.unit_id
                )));
            }
            let unit = units
                .iter()
                .find(|u| crate::auth::same_id(&u.id, &input.unit_id))
                .ok_or_else(|| {
                    not_found(format!("Unit {} not found in this site", input.unit_id))
                })?;
            let existing = self
                .store
                .read(|inner| {
                    inner
                        .finance
                        .heat_readings
                        .iter()
                        .find(|r| r.period_id == id && crate::auth::same_id(&r.unit_id, &unit.id))
                        .map(|r| r.id)
                })
                .await;
            let weight = match input.area_weight.or(unit.land_share) {
                Some(weight) => weight,
                None => {
                    return Err(conflict(missing_land_share_message(std::slice::from_ref(
                        &unit.label,
                    ))))
                }
            };
            if weight < 0 {
                return Err(invalid("area_weight must not be negative"));
            }
            let reading = HeatMeterReading {
                id: existing.unwrap_or(0),
                period_id: id,
                unit_id: unit.id.clone(),
                area_weight: weight,
                previous_reading: input.previous_reading,
                current_reading: input.current_reading,
            };
            self.store.upsert(reading, col::heat_readings).await?;
        }
        self.store.read(|inner| view(inner, &period, &units)).await
    }

    /// Stores the shares and accrues one liability per unit for its occupant.
    pub async fn approve(&self, caller: &Caller, id: i64) -> FinanceResult<HeatPeriodView> {
        let mut period = self.find(&caller.site_id, id).await?;
        if period.status != "DRAFT" {
            return Err(conflict("The period is already approved"));
        }
        // Approval requires the same unit set record_readings accepts.
        let units = self.units_of(&caller.site_id).await?;
        let required_units: Vec<(String, String)> = units
            .iter()
            .map(|unit| (unit.id.clone(), unit.label.clone()))
            .collect();
        let shares = self
            .store
            .read(|inner| preview(inner, &period, &units))
            .await?;
        let mut missing = missing_reading_labels(&required_units, &shares);
        missing.sort_by(|a, b| flat_key(a).cmp(&flat_key(b)));
        if shares.is_empty() {
            return Err(conflict("Record the meter readings first"));
        }
        if !missing.is_empty() {
            return Err(conflict(format!(
                "Readings are missing for: {}",
                missing.join(", ")
            )));
        }
        let tenanted = self.store.tenanted_units(&caller.site_id).await?;
        let owned = self.store.owned_units(&caller.site_id).await?;
        let debtor_of = |unit_id: &str| {
            let has = |ids: &std::collections::HashSet<String>| {
                ids.iter().any(|id| crate::auth::same_id(id, unit_id))
            };
            primary_debtor(has(&owned), has(&tenanted))
        };
        // Checked before anything is posted, so a refusal leaves no partial charges.
        if let Some((_, refusal)) = self
            .ownerless_refusal(&caller.site_id, &shares, &units)
            .await?
        {
            return Err(conflict(refusal));
        }
        for s in shares {
            // A zero share posts no charge, so its debtor type is never stored.
            let debtor = debtor_of(&s.unit_id).unwrap_or(DebtorType::Owner);
            let mut due_id = None;
            if s.total_amount > Decimal::ZERO {
                let due = DuesLiability {
                    id: String::new(),
                    unit_id: s.unit_id.clone(),
                    period: heating_period_label(&period.label),
                    principal_amount: s.total_amount,
                    delay_penalty: Decimal::ZERO,
                    total_amount: s.total_amount,
                    due_date: period.due_date,
                    status: DebtStatus::Pending,
                    paid_principal: Decimal::ZERO,
                    paid_penalty: Decimal::ZERO,
                    debtor_type: debtor,
                    expense_type: ExpenseType::OperationalDues,
                    penalty_accrued_through: None,
                    grace_days: 0,
                    effective_due_date: None,
                    liable_person_id: None,
                };
                due_id = self.store.insert_due(due).await?.map(|d| d.id);
            }
            let share = HeatCostShare {
                id: 0,
                period_id: period.id,
                unit_id: s.unit_id.clone(),
                fixed_amount: s.fixed_amount,
                consumption_amount: s.consumption_amount,
                total_amount: s.total_amount,
                due_id,
            };
            self.store.insert(share, col::heat_shares).await?;
        }
        period.status = "APPROVED".into();
        period.approved_by = Some(caller.actor());
        period.approved_at = Some(Utc::now());
        let saved = self.store.update(period, col::heat_periods).await?;
        self.store.read(|inner| view(inner, &saved, &units)).await
    }
}

#[cfg(test)]
mod unit_inventory_tests {
    use super::{missing_reading_labels, HeatShareView};
    use rust_decimal::Decimal;

    #[test]
    fn heating_period_label_prefixes_the_debt_type_once() {
        assert_eq!(super::heating_period_label("Ocak 2026"), "Isınma Ocak 2026");
        assert_eq!(
            super::heating_period_label("Isınma Ekim 2026"),
            "Isınma Ekim 2026"
        );
        assert_eq!(
            super::heating_period_label("Ekim 2026 isinma"),
            "Ekim 2026 isinma"
        );
    }

    #[test]
    fn approval_ignores_stale_memory_unit_when_database_inventory_is_canonical() {
        let canonical_units = vec![("42".to_string(), "A Blok D:1".to_string())];
        let stale_memory_units = vec![
            ("99".to_string(), "A Blok D:1".to_string()),
            canonical_units[0].clone(),
        ];
        let shares = vec![HeatShareView {
            unit_id: "42".to_string(),
            unit_label: "A Blok D:1".to_string(),
            consumption: Decimal::new(5, 0),
            fixed_amount: Decimal::new(50, 2),
            consumption_amount: Decimal::new(50, 2),
            total_amount: Decimal::ONE,
            due_id: None,
            reading_missing: false,
        }];

        assert!(missing_reading_labels(&canonical_units, &shares).is_empty());
        assert_eq!(
            missing_reading_labels(&stale_memory_units, &shares),
            vec!["A Blok D:1"]
        );
    }
}

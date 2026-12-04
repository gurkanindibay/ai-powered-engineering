//! Core site, directory, unit, tariff, and occupancy boot loaders.

use chrono::{DateTime, NaiveDate, Utc};
use deadpool_postgres::Transaction;
use rust_decimal::Decimal;
use tracing::info;

use super::base::DbResult;
use super::sync_snapshot::{upsert_by_id, DbLoadedSnapshot};
use crate::domain::VirtualIbanService;
use crate::models::*;

pub(crate) async fn load_core_tables(
    client: &Transaction<'_>,
    out: &mut DbLoadedSnapshot,
) -> DbResult<()> {
    // 1. Load Sites
    {
        let rows = client.query("SELECT id, name, address, slug, status, plan_type, license_end_date, timezone, tax_id, tax_office, proration_enabled FROM sites WHERE deleted_at IS NULL",
            &[],).await?;
        for row in rows {
            let id: i64 = row.get(0);
            let name: String = row.get(1);
            let address: String = row.get::<_, Option<String>>(2).unwrap_or_default();
            let slug: String = row
                .get::<_, Option<String>>(3)
                .unwrap_or_else(|| id.to_string());
            let status = row
                .get::<_, Option<SiteStatus>>(4)
                .unwrap_or(SiteStatus::Active);
            let plan_type = row
                .get::<_, Option<PlanType>>(5)
                .unwrap_or(PlanType::Standard);
            let license_end_date: Option<NaiveDate> = row.get(6);
            let timezone = row
                .get::<_, Option<String>>(7)
                .unwrap_or_else(crate::models::default_site_timezone);

            let s = Site {
                id: id.to_string(),
                name,
                address,
                slug,
                status,
                plan_type,
                license_end_date: license_end_date.unwrap_or_else(|| {
                    crate::domain::clock::default_license_end(
                        &timezone,
                        crate::e2e_clock::now_utc(),
                    )
                }),
                timezone,
                tax_id: row.get(8),
                tax_office: row.get(9),
                proration_enabled: row.get(10),
            };

            upsert_by_id(&mut out.sites, s, |x| &x.id);
        }
        info!("Loaded {} sites from PostgreSQL", out.sites.len());
    }

    // 1b. Load the accrual schedule of every site (STORY-07-10)
    {
        let rows = client.query("SELECT id, accrual_day, due_day, grace_days, catch_up_limit_months, go_live_date FROM sites WHERE deleted_at IS NULL", &[]).await?;
        out.site_accrual_schedules.clear();
        for row in rows {
            let id: i64 = row.get(0);
            let value = |i: usize| u32::try_from(row.get::<_, i16>(i)).unwrap_or(0);
            out.site_accrual_schedules.insert(
                id.to_string(),
                crate::domain::accrual_schedule::AccrualSchedule {
                    accrual_day: value(1),
                    due_day: value(2),
                    grace_days: value(3),
                    catch_up_limit_months: value(4),
                    go_live_date: row.get(5),
                },
            );
        }
    }

    // 2. Load Users
    {
        // person-scope: platform — startup load of every site
        let rows = client.query("SELECT u.id, u.site_id, COALESCE(p.full_name, ''), u.email, COALESCE(p.phone, ''), u.password_hash, u.role, u.must_change_password, u.auth_provider, u.google_sub, u.avatar_url, u.created_at, u.person_id
             FROM users u
             LEFT JOIN persons p ON u.person_id = p.id
             WHERE u.is_active AND (u.site_id IS NULL OR EXISTS (SELECT 1 FROM sites s WHERE s.id = u.site_id AND s.deleted_at IS NULL))",
            &[],).await?;
        for row in rows {
            let id: i64 = row.get(0);
            let site_id: Option<i64> = row.get(1);
            let full_name: String = row.get(2);
            let email: String = row.get(3);
            let phone: Option<String> = row.get(4);
            let password_hash: Option<String> = row.get(5);
            let role_str: String = row.get(6);
            let must_change_password: bool = row.get(7);
            let auth_provider: Option<String> = row.get(8);
            let google_sub: Option<String> = row.get(9);
            let avatar_url: Option<String> = row.get(10);
            let created_at: Option<DateTime<Utc>> = row.get(11);
            let person_id: Option<i64> = row.try_get(12).ok().flatten();

            let user = User {
                id: id.to_string(),
                site_id: site_id.map(|s| s.to_string()).unwrap_or_default(),
                full_name,
                email,
                phone: phone.unwrap_or_default(),
                password_hash,
                role: Role::parse(&role_str)?,
                must_change_password,
                auth_provider: auth_provider
                    .as_deref()
                    .map(AuthProvider::from_str_loose)
                    .unwrap_or(AuthProvider::Local),
                google_sub,
                avatar_url,
                created_at: created_at.unwrap_or_else(Utc::now),
                person_id,
            };

            // Drop any in-memory bootstrap copy of the same account.
            out.users
                .retain(|u| u.id == user.id || !u.email.eq_ignore_ascii_case(&user.email));
            upsert_by_id(&mut out.users, user, |x| &x.id);
        }
        info!("Loaded {} users from PostgreSQL", out.users.len());
    }

    // 2b. Load Persons into users out for resident resolution
    {
        let rows = client
            .query(
                // F6: the current role is derived from what the person holds now (V23).
                // person-scope: platform — startup load of every person
                "SELECT p.id, p.full_name, p.email, p.phone, COALESCE(r.derived_role, 'HOME_RESIDENT'), COALESCE(p.site_id::text, '') \
                 FROM persons p JOIN v_person_roles r ON r.person_id = p.id \
                 WHERE p.deleted_at IS NULL AND (p.site_id IS NULL OR EXISTS (SELECT 1 FROM sites s WHERE s.id = p.site_id AND s.deleted_at IS NULL))",
                &[],
            )
            .await?;
        for row in rows {
            let p_id: i64 = row.get(0);
            let p_name: String = row.get(1);
            let p_email: Option<String> = row.get(2);
            let p_phone: Option<String> = row.get(3);
            let p_type: String = row.get(4);
            let role = Role::parse(&p_type)?;
            let p_site: String = row.get(5);

            // Persons live in their own id namespace (`person-<id>`) so they can
            // never collide with, or overwrite, a real login account.
            let user = User {
                id: format!("person-{}", p_id),
                // Persons belong to one site (V21); the in-memory copy keeps it.
                site_id: p_site,
                full_name: p_name,
                email: p_email.unwrap_or_else(|| format!("kisi-{}@sitepulse.local", p_id)),
                phone: p_phone.unwrap_or_default(),
                password_hash: None,
                role,
                must_change_password: false,
                auth_provider: AuthProvider::Local,
                google_sub: None,
                avatar_url: None,
                created_at: Utc::now(),
                person_id: Some(p_id),
            };

            upsert_by_id(&mut out.users, user, |x| &x.id);
        }
        info!(
            "Loaded {} persons into users from PostgreSQL",
            out.users.len()
        );
    }

    // 3. Load Units
    {
        let rows = client.query("SELECT id, block_id, unit_number, floor, land_share, owner_person_id, tenant_person_id, site_id, virtual_iban, house_type, (created_at AT TIME ZONE 'UTC')::date, monthly_tariff_override FROM units WHERE deleted_at IS NULL",
            &[],).await?;
        for row in rows {
            let id: i64 = row.get(0);
            let block_id: i64 = row.get(1);
            let unit_number: i32 = row.get(2);
            let floor: i32 = row.get(3);
            let land_share: i32 = row.get(4);
            let owner_person_id: Option<i64> = row.get(5);
            let tenant_person_id: Option<i64> = row.get(6);
            let site_id: Option<i64> = row.get(7);
            let virtual_iban: Option<String> = row.get(8);
            let house_type: Option<String> = row.get(9);
            let created_on: Option<NaiveDate> = row.get(10);
            let monthly_tariff_override: Option<Decimal> = row.get(11);

            let block_label = if block_id == 1 { "blok-A" } else { "blok-B" };
            let resolved_viban = virtual_iban.or_else(|| {
                VirtualIbanService::generate_virtual_iban(
                    VirtualIbanService::KUVEYT_TURK_BANK_CODE,
                    &site_id.map(|s| s.to_string()).unwrap_or_default(),
                    block_label,
                    unit_number,
                )
                .ok()
            });

            let unit = IndependentUnit {
                id: id.to_string(),
                site_id: site_id.map(|s| s.to_string()).unwrap_or_default(),
                block_id: block_id.to_string(),
                unit_number,
                floor,
                land_share,
                owner_user_id: owner_person_id.map(|p| format!("person-{}", p)),
                tenant_user_id: tenant_person_id.map(|p| format!("person-{}", p)),
                virtual_iban: resolved_viban,
                house_type,
                monthly_tariff_override,
                created_on,
            };

            // Register unit payer names (tenant first as primary payer, then owner)
            for (p_id, primary) in [(tenant_person_id, true), (owner_person_id, false)] {
                let Some(p_id) = p_id else { continue };
                let key = format!("person-{}", p_id);
                if let Some(p) = out.users.iter().find(|u| u.id == key) {
                    let name = p.full_name.clone();
                    let entry = out.unit_payer_names.entry(unit.id.clone()).or_default();
                    if !entry.contains(&name) {
                        if primary {
                            entry.insert(0, name)
                        } else {
                            entry.push(name)
                        }
                    }
                }
            }

            upsert_by_id(&mut out.units, unit, |x| &x.id);
        }
        info!("Loaded {} units from PostgreSQL", out.units.len());
    }

    // 3b. Load House Types (Tariffs)
    {
        let rows = client
            .query(
                "SELECT id, site_id, type_name, dues_amount, description FROM house_types",
                &[],
            )
            .await?;
        for row in rows {
            let id: i64 = row.get(0);
            let site_id: i64 = row.get(1);
            let type_name: String = row.get(2);
            let dues_amount: Decimal = row.get(3);
            let description: Option<String> = row.get(4);

            let ht = crate::models::HouseTypeTariff {
                id: id.to_string(),
                site_id: site_id.to_string(),
                type_name,
                dues_amount,
                description,
            };

            let legacy_site_id = format!("site-{}", site_id);
            if let Some(pos) = out.house_types.iter().position(|h| {
                h.id == ht.id || (h.site_id == ht.site_id && h.type_name == ht.type_name)
            }) {
                out.house_types[pos] = ht.clone();
            } else {
                out.house_types.push(ht.clone());
            }
            if !out
                .house_types
                .iter()
                .any(|h| h.site_id == legacy_site_id && h.type_name == ht.type_name)
            {
                let mut legacy_ht = ht;
                legacy_ht.site_id = legacy_site_id;
                out.house_types.push(legacy_ht);
            }
        }
        info!(
            "Loaded {} house type tariffs from PostgreSQL",
            out.house_types.len()
        );
    }

    // 3c. Load Blocks
    {
        let rows = client
            .query(
                "SELECT id, site_id, block_name, total_floors FROM blocks",
                &[],
            )
            .await?;
        for row in rows {
            let id: i64 = row.get(0);
            let site_id: i64 = row.get(1);
            let block_name: String = row.get(2);
            let total_floors: i32 = row.get(3);

            let block = crate::models::BlockDto {
                id: id.to_string(),
                site_id: site_id.to_string(),
                block_name: block_name.clone(),
                total_floors,
            };

            let legacy_site_id = format!("site-{}", site_id);
            if let Some(pos) = out.blocks.iter().position(|b| {
                b.id == block.id || (b.site_id == block.site_id && b.block_name == block.block_name)
            }) {
                out.blocks[pos] = block.clone();
            } else {
                out.blocks.push(block.clone());
            }
            if !out
                .blocks
                .iter()
                .any(|b| b.site_id == legacy_site_id && b.block_name == block.block_name)
            {
                let mut legacy_b = block;
                legacy_b.site_id = legacy_site_id;
                out.blocks.push(legacy_b);
            }
        }
        info!("Loaded {} blocks from PostgreSQL", out.blocks.len());
    }

    // 7. Load Pending Registrations
    {
        let rows = client.query("SELECT request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status, submitted_at FROM pending_registrations",
            &[],).await?;
        for row in rows {
            let req = PendingRegistrationResponse {
                request_id: row.get(0),
                site_id: row.get::<_, i64>(1).to_string(),
                block: row.get(2),
                unit_no: row.get(3),
                floor: row.get(4),
                full_name: row.get(5),
                email: row.get(6),
                phone: row.get(7),
                is_resident: row.get(8),
                status: row.get(9),
                submitted_at: row
                    .get::<_, Option<DateTime<Utc>>>(10)
                    .unwrap_or_else(Utc::now),
            };
            if let Some(pos) = out
                .pending_registrations
                .iter()
                .position(|r| r.request_id == req.request_id)
            {
                out.pending_registrations[pos] = req;
            } else {
                out.pending_registrations.push(req);
            }
        }
        info!(
            "Loaded {} pending registrations from PostgreSQL",
            out.pending_registrations.len()
        );
    }

    // 8. Load Household Members (occupancy_members — the canonical table)
    {
        let rows = client
            .query(
                r#"
            SELECT uo.unit_id, om.id, om.full_name, om.relationship, om.phone, om.email,
                   om.occupancy_id, om.person_id, om.resident_user_id,
                   (uo.occupancy_type = 'OWNER') AS is_owner
            FROM occupancy_members om
            JOIN unit_occupancies uo ON om.occupancy_id = uo.id
            WHERE uo.is_active = true
            ORDER BY om.id ASC
            "#,
                &[],
            )
            .await?;
        for row in rows {
            let unit_id: i64 = row.get(0);
            let key = unit_id.to_string();
            let member = UnitMemberDto {
                resident_id: row.get::<_, i64>(1).to_string(),
                full_name: row.get(2),
                relationship: row.get(3),
                phone: row.get::<_, Option<String>>(4).unwrap_or_default(),
                email: row.get::<_, Option<String>>(5).unwrap_or_default(),
                is_owner: row.get(9),
                occupancy_id: row.try_get(6).ok().flatten(),
                person_id: row.try_get(7).ok().flatten(),
                resident_user_id: row.try_get(8).ok().flatten(),
            };
            let list = out.unit_members.entry(key).or_default();
            if !list.iter().any(|m| m.resident_id == member.resident_id) {
                list.push(member);
            }
        }
        info!(
            "Loaded household members for {} units from PostgreSQL",
            out.unit_members.len()
        );
    }

    // 8b. Load Occupancy History
    {
        let rows = client
            .query(
                // person-scope: platform — startup load of occupancy history
                r#"
            SELECT uo.id, uo.unit_id, uo.person_id, p.full_name, p.phone, p.email,
                   uo.occupancy_type, uo.start_date, uo.end_date, uo.is_active,
                   COALESCE(uo.exit_balance, 0.00), uo.notes, uo.created_at
            FROM unit_occupancies uo
            JOIN persons p ON uo.person_id = p.id
            ORDER BY uo.start_date ASC
            "#,
                &[],
            )
            .await?;
        for row in rows {
            let id: i64 = row.get(0);
            let unit_id: i64 = row.get(1);
            let person_id: i64 = row.get(2);
            let person_name: String = row.get(3);
            let person_phone: Option<String> = row.get(4);
            let person_email: Option<String> = row.get(5);
            let role: DebtorType = row.get(6);
            let start_date: NaiveDate = row.get(7);
            let end_date: Option<NaiveDate> = row.get(8);
            let is_active: bool = row.get(9);
            let exit_balance: Decimal = row.get(10);
            let notes: Option<String> = row.get(11);
            let created_at: Option<DateTime<Utc>> = row.get(12);

            let item = OccupancyHistoryItem {
                id,
                unit_id,
                person_id,
                person_name,
                person_phone,
                person_email,
                role,
                start_date: start_date.to_string(),
                end_date: end_date.map(|d| d.to_string()),
                is_active,
                exit_balance,
                notes,
                created_at: created_at.unwrap_or_else(Utc::now),
            };

            let key = unit_id.to_string();
            let history = out.unit_occupancies.entry(key).or_default();
            if !history.iter().any(|h| h.id == item.id) {
                history.push(item);
            }
        }
        info!(
            "Loaded occupancy history for {} units from PostgreSQL",
            out.unit_occupancies.len()
        );
    }

    // 9. Load Invitation Tokens
    {
        let rows = client.query("SELECT token, site_id, unit_id, building, unit_number, relationship, invite_url, security_notice, expires_at FROM invitation_tokens",
            &[],).await?;
        for row in rows {
            let token: String = row.get(0);
            let unit_id: Option<i64> = row.get(2);
            let building: Option<String> = row.get(3);
            let unit_number: Option<String> = row.get(4);
            let relationship: Option<String> = row.get(5);
            let invite_url: String = row.get(6);
            let security_notice: Option<String> = row.get(7);
            let expires_at: DateTime<Utc> = row.get(8);

            let invite = UnitInviteLinkResponse {
                invite_url,
                token: token.clone(),
                unit_id: unit_id.map(|v| v.to_string()).unwrap_or_default(),
                building: building.unwrap_or_default(),
                unit_number: unit_number.unwrap_or_default(),
                relationship: relationship.unwrap_or_default(),
                expires_at,
                security_notice: security_notice.unwrap_or_default(),
            };
            out.unit_invite_tokens.insert(token, invite);
        }
    }

    Ok(())
}
